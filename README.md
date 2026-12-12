# GitHub Self-Hosted Runner (Ubuntu 20.04 + Host Docker)

基于 Ubuntu 20.04 的 GitHub Actions Self-Hosted Runner，通过挂载宿主机 `/var/run/docker.sock`（Docker-outside-of-Docker）支持在 Workflow 中直接使用宿主机 Docker。

## 快速开始

1. 复制环境变量模板并填写配置：

```bash
cp .env.example .env
```

编辑 `.env`，配置 `GITHUB_URL` 和 `GITHUB_TOKEN`（或 `RUNNER_TOKEN`）。

2. 构建并启动 Runner：

```bash
docker compose up -d --build
```

3. 查看运行日志：

```bash
docker compose logs -f
```

4. 停止并注销 Runner：

```bash
docker compose down
```

容器收到停止信号时会自动调用 `config.sh remove` 注销 Runner。

## 注意事项

- **宿主机 Docker 权限**：`entrypoint.sh` 启动时会自动读取 `/var/run/docker.sock` 的 GID 并将容器内 `runner` 用户加入对应组，无需以 root 运行 Runner。
- **工作目录同路径挂载**：`docker-compose.yml` 将 `${RUNNER_WORKDIR}`（默认 `/tmp/github-runner-work`）按相同路径挂载到宿主机与容器内，确保 Workflow 中运行 `docker run -v "$GITHUB_WORKSPACE:..."` 时宿主机 Docker 能够正确找到对应文件。
- **多实例扩容**：如需同时运行多个 Runner，可移除 `docker-compose.yml` 中的 `container_name` 并留空 `.env` 中的 `RUNNER_NAME`，然后使用 `docker compose up -d --scale github-runner=2`。
