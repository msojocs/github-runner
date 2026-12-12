# GitHub Self-Hosted Runner (Ubuntu 20.04 + Host Docker)

基于 Ubuntu 20.04 的 GitHub Actions Self-Hosted Runner，通过挂载宿主机 `/var/run/docker.sock`（Docker-outside-of-Docker）支持在 Workflow 中直接使用宿主机 Docker，默认示例采用**一仓一容器**的多仓库模式（复用同一镜像）。

## 快速开始

1. 复制环境变量模板并填写配置：

```bash
cp .env.example .env
```

编辑 `.env`，填写公共的 `GITHUB_TOKEN` 以及各仓库地址（`REPO_A_URL`、`REPO_B_URL` 等）。

2. 构建并启动 Runner：

```bash
docker compose up -d --build
```

> 如仅需启动某一个仓库的 Runner，可执行 `docker compose up -d runner-repo-a`。

3. 查看运行日志：

```bash
docker compose logs -f
```

4. 停止并注销 Runner：

```bash
docker compose down
```

容器收到停止信号时会自动调用 `config.sh remove` 注销 Runner。

## 并发与多仓库扩展

- **单仓库并发**：在 `.env` 中调大对应仓库的 `REPO_A_REPLICAS`（默认 `1`），再执行 `docker compose up -d` 即可自动扩容或缩容；每个副本会自动以 `<RUNNER_NAME_PREFIX>-<hostname>` 注册并使用独立工作子目录，互不干扰。
- **添加更多仓库**：在 `docker-compose.yml` 中复制一个 `runner-repo-*` 服务块，修改 `deploy.replicas`、`GITHUB_URL`、`RUNNER_NAME_PREFIX` 以及独立的 `RUNNER_WORKDIR` 子目录即可。

## 注意事项

- **宿主机 Docker 权限**：`entrypoint.sh` 启动时会自动读取 `/var/run/docker.sock` 的 GID 并将容器内 `runner` 用户加入对应组，无需以 root 运行 Runner。
- **工作目录隔离与同路径挂载**：每个仓库使用 `${RUNNER_WORKDIR_BASE}/<repo>` 独立子目录，且宿主机与容器保持相同路径，既避免多仓库并行冲突，又确保 Workflow 中执行 `docker run -v "$GITHUB_WORKSPACE:..."` 时宿主机 Docker 能正确挂载文件。
- **组织级共享**：如果仓库都在同一个 GitHub Organization 下，只需保留一个 service 并将 `GITHUB_URL` 设为 `https://github.com/your-org` 即可供组织内所有仓库共用。
