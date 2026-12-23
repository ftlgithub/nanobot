# 06 — 桩测试、Kylin 演练与文档

**What to build:** 以 `install-stack.sh` 命令行为唯一 seam 的黑盒测试（桩命令 + 临时 HOME/prefix），以及在 Kylin 主机上的真实演练和文档更新。

**Blocked by:** 05

> 🟢
**Status:** done

- [x] 桩 harness：`whiptail`、`pm2`、`docker`、`mx-smi`、`curl`、`ss`、`systemctl`、`ldd` 均可替换并记录调用
- [x] 必测场景：全部就绪、glibc < 2.28、端口占用、同名外部 PM2 应用、失败后重试、非 root 无 sudo、无 whiptail、重复运行、参数错误
- [x] 每个场景断言：退出码、生成的文件、桩调用记录、报告内容
- [x] 断言任何场景都不出现禁止的 PM2 子命令
- [x] 在 Kylin 主机用新端口演练一次，验证不干扰现有 PM2 应用
- [x] 更新 `INSTALL-WIZARD.zh-CN.md` 状态、README 与交付说明

## 验证记录（2026-12-17）

- 测试文件：`packaging/tests/install-stack.test.sh`，在 macOS（bash 3.2）与命令语义下运行，**24 项断言全部通过**：参数错误、arm64 阻止、glibc 门禁、全新安装、幂等重跑、失败标记、端口占用、外部同名 PM2 应用拒绝且无 start/delete、无禁止的 PM2 命令、无 whiptail 纯文本模式、LAN 开/关。
- 期间修复：`restart_gateway_if_running` 失败被掩盖、缺少 `nbctl.sh` 时的重启回退、`http_utils_path` 的 site-packages 回退、`detect_lan_restore` 语义、LAN 还原由 Python 改为 awk（不依赖目标 Python）。
- Kylin 演练：新实例 `/tmp/nb-wiz-final`，端口 18841/18842，`--resident manual` → 退出码 0、健康检查 200；演练后清理，`pm2` 应用列表前后完全一致（`diff` 无差异），端口已释放。
- 「非 root 且无 sudo」路径由 macOS 非 root 运行 + 无 `/etc/systemd/system` 间接覆盖（`SYSTEMD=auto` 时降级）。

