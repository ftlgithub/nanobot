# 02 — 环境检测与组件选择

**What to build:** 只读环境检测屏与组件多选屏。检测操作系统、架构、glibc、沐曦卡、GPU1 余量、磁盘、内存、端口、pm2/docker/whiptail；不满足项说明原因与受影响组件，允许继续安装可行部分。组件选择支持主程序（未安装时强制）、extras、TTS、ASR、TTS 局域网。

**Blocked by:** 01

> 🟢
**Status:** done

- [x] 检测项：`/etc/os-release`、`uname -m`、`ldd --version`、`mx-smi -L` / `--show-memory`、`df -h`、`free -g`、`ss -ltn`（回退 `netstat`）、`command -v`
- [x] glibc < 2.28 时 TTS/ASR 置灰并说明原因；glibc < 2.17 阻止主包
- [x] GPU1 余量 < 20 GB、内存 < 32 GB 时警告
- [x] 端口占用显示占用进程信息
- [x] 组件清单与依赖关系（ASR 需 docker；PM2 需 pm2）
- [x] 「继续 / 重新检测 / 退出」流程
- [x] `--check` 模式输出检测结果后退出，不修改任何文件

## 验证记录（2026-12-16）

在 Kylin V11 + 2 × N260 主机（`.26`）实测：

- `--check`：OS/架构/glibc 2.38/2 张沐曦卡/GPU1 约 26 GB/`/dev/mxcd` 存在/内存 125 GB/磁盘 650 GB 均正确；占用端口 18790、8765、8081、9100 均列出占用进程（nanobot-gateway、python、docker-proxy）。
- 全部组件判定可安装；`--yes --components main,tts,asr` 输出安装计划，退出码 0。
- `--yes --components tts --prefix /tmp/empty-prefix`：未检测到主程序 → 自动强制加入 `main`。
- 无 `free` 的环境显示 `内存：unknown`；非 x86_64 平台（开发机 arm64）所有组件被正确阻止。
