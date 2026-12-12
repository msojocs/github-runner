FROM ubuntu:20.04

ARG RUNNER_VERSION=latest
ARG DOCKER_APT_REPO=https://download.docker.com/linux/ubuntu
ARG TARGETARCH

ENV DEBIAN_FRONTEND=noninteractive

# 安装基础依赖和常用 CI 工具
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    wget \
    git \
    jq \
    unzip \
    zip \
    tar \
    gnupg \
    lsb-release \
    sudo \
    gosu \
    build-essential \
    apt-transport-https \
    software-properties-common \
    libicu66 \
    libssl1.1 \
    && rm -rf /var/lib/apt/lists/*

# 安装 Docker CLI 及插件（用于连接宿主机 /var/run/docker.sock）
RUN install -m 0755 -d /etc/apt/keyrings \
    && curl -fsSL --retry 3 "${DOCKER_APT_REPO}/gpg" | gpg --dearmor -o /etc/apt/keyrings/docker.gpg \
    && chmod a+r /etc/apt/keyrings/docker.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] ${DOCKER_APT_REPO} $(lsb_release -cs) stable" \
       > /etc/apt/sources.list.d/docker.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends -o Acquire::Retries=5 \
       docker-ce-cli \
       docker-buildx-plugin \
       docker-compose-plugin \
    && rm -rf /var/lib/apt/lists/*

# 创建 runner 用户并授予无密码 sudo 权限
RUN useradd -m -s /bin/bash runner \
    && echo "runner ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/runner \
    && chmod 0440 /etc/sudoers.d/runner

WORKDIR /actions-runner

# 下载并安装 GitHub Actions Runner
RUN set -eux; \
    ARCH="${TARGETARCH:-$(dpkg --print-architecture)}"; \
    case "$ARCH" in \
        amd64|x86_64) RUNNER_ARCH="x64" ;; \
        arm64|aarch64) RUNNER_ARCH="arm64" ;; \
        *) echo "Unsupported architecture: $ARCH" && exit 1 ;; \
    esac; \
    VERSION="${RUNNER_VERSION}"; \
    if [ "${VERSION}" = "latest" ]; then \
        VERSION="$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/actions/runner/releases/latest | sed -E 's|.*/tag/v||')"; \
    fi; \
    test -n "${VERSION}"; \
    curl -fsSL --retry 3 "https://github.com/actions/runner/releases/download/v${VERSION}/actions-runner-linux-${RUNNER_ARCH}-${VERSION}.tar.gz" -o runner.tar.gz; \
    tar xzf runner.tar.gz; \
    rm -f runner.tar.gz; \
    ./bin/installdependencies.sh; \
    chown -R runner:runner /actions-runner

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
