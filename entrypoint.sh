#!/usr/bin/env bash
set -euo pipefail

# 1. 配置宿主机 Docker Socket 权限，使 runner 用户可直接运行 docker 命令
DOCKER_SOCK="/var/run/docker.sock"
if [ -S "${DOCKER_SOCK}" ]; then
    SOCK_GID="$(stat -c '%g' "${DOCKER_SOCK}")"
    EXISTING_GROUP="$(getent group "${SOCK_GID}" | cut -d: -f1 || true)"
    if [ -n "${EXISTING_GROUP}" ]; then
        usermod -aG "${EXISTING_GROUP}" runner
    else
        groupadd -g "${SOCK_GID}" docker-host
        usermod -aG docker-host runner
    fi
fi

# 2. 解析 Runner 名称并准备隔离的工作目录（兼容多副本并发）
if [ -n "${RUNNER_NAME:-}" ]; then
    EFFECTIVE_RUNNER_NAME="${RUNNER_NAME}"
elif [ -n "${RUNNER_NAME_PREFIX:-}" ]; then
    EFFECTIVE_RUNNER_NAME="${RUNNER_NAME_PREFIX}-$(hostname)"
else
    EFFECTIVE_RUNNER_NAME="$(hostname)"
fi

RUNNER_WORKDIR_ROOT="${RUNNER_WORKDIR:-/tmp/github-runner-work}"
RUNNER_INSTANCE_WORKDIR="${RUNNER_WORKDIR_ROOT}/${EFFECTIVE_RUNNER_NAME}"
mkdir -p "${RUNNER_INSTANCE_WORKDIR}"
chown -R runner:runner "${RUNNER_INSTANCE_WORKDIR}"

# 3. 校验必填参数
if [ -z "${GITHUB_URL:-}" ]; then
    echo "Error: GITHUB_URL is required (e.g. https://github.com/owner/repo or https://github.com/org)." >&2
    exit 1
fi

GITHUB_URL="${GITHUB_URL%/}"
API_URL="${GITHUB_API_URL:-https://api.github.com}"

# 解析是仓库级别还是组织级别
get_token_endpoint() {
    local url="$1"
    local path="${url#https://github.com/}"
    path="${path#http://github.com/}"
    local slash_count
    slash_count="$(awk -F'/' '{print NF-1}' <<< "${path}")"

    if [ "${slash_count}" -eq 1 ]; then
        echo "${API_URL}/repos/${path}/actions/runners/registration-token"
    elif [ "${slash_count}" -eq 0 ]; then
        echo "${API_URL}/orgs/${path}/actions/runners/registration-token"
    else
        echo "Error: Unsupported GITHUB_URL format: ${url}" >&2
        exit 1
    fi
}

get_remove_token_endpoint() {
    local url="$1"
    local path="${url#https://github.com/}"
    path="${path#http://github.com/}"
    local slash_count
    slash_count="$(awk -F'/' '{print NF-1}' <<< "${path}")"

    if [ "${slash_count}" -eq 1 ]; then
        echo "${API_URL}/repos/${path}/actions/runners/remove-token"
    elif [ "${slash_count}" -eq 0 ]; then
        echo "${API_URL}/orgs/${path}/actions/runners/remove-token"
    else
        echo ""
    fi
}

fetch_api_token() {
    local endpoint="$1"
    local response
    response="$(curl -fsSL -X POST \
        -H "Authorization: token ${GITHUB_TOKEN}" \
        -H "Accept: application/vnd.github+json" \
        "${endpoint}")"
    jq -r '.token // empty' <<< "${response}"
}

REG_TOKEN="${RUNNER_TOKEN:-}"
if [ -z "${REG_TOKEN}" ]; then
    if [ -z "${GITHUB_TOKEN:-}" ]; then
        echo "Error: Either GITHUB_TOKEN or RUNNER_TOKEN must be set." >&2
        exit 1
    fi
    TOKEN_ENDPOINT="$(get_token_endpoint "${GITHUB_URL}")"
    echo "Requesting registration token from ${TOKEN_ENDPOINT}..."
    REG_TOKEN="$(fetch_api_token "${TOKEN_ENDPOINT}")"
    if [ -z "${REG_TOKEN}" ]; then
        echo "Error: Failed to obtain registration token. Check GITHUB_TOKEN permissions and GITHUB_URL." >&2
        exit 1
    fi
fi

# 4. 组装 config.sh 参数
CONFIG_ARGS=(
    --unattended
    --url "${GITHUB_URL}"
    --token "${REG_TOKEN}"
    --name "${EFFECTIVE_RUNNER_NAME}"
    --work "${RUNNER_INSTANCE_WORKDIR}"
    --replace
)

if [ -n "${RUNNER_LABELS:-}" ]; then
    CONFIG_ARGS+=(--labels "${RUNNER_LABELS}")
fi

if [ -n "${RUNNER_GROUP:-}" ]; then
    CONFIG_ARGS+=(--runnergroup "${RUNNER_GROUP}")
fi

if [ "${EPHEMERAL:-false}" = "true" ]; then
    CONFIG_ARGS+=(--ephemeral)
fi

cd /actions-runner

echo "Configuring runner '${EFFECTIVE_RUNNER_NAME}' for ${GITHUB_URL} (workdir: ${RUNNER_INSTANCE_WORKDIR})..."
gosu runner ./config.sh "${CONFIG_ARGS[@]}"

# 5. 退出时自动注销 Runner
cleanup() {
    echo "Removing runner '${EFFECTIVE_RUNNER_NAME}'..."
    local remove_token="${REG_TOKEN}"
    if [ -n "${GITHUB_TOKEN:-}" ]; then
        local remove_endpoint
        remove_endpoint="$(get_remove_token_endpoint "${GITHUB_URL}")"
        if [ -n "${remove_endpoint}" ]; then
            local fetched
            fetched="$(fetch_api_token "${remove_endpoint}" || true)"
            if [ -n "${fetched}" ]; then
                remove_token="${fetched}"
            fi
        fi
    fi
    gosu runner ./config.sh remove --token "${remove_token}" || true
}

trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM

# 6. 启动 Runner
gosu runner ./run.sh &
RUNNER_PID=$!
wait "${RUNNER_PID}"
