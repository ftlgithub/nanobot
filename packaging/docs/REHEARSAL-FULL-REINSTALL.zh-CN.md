# 演练方案：.26 语音栈全新重装

> 状态：**已确认，等待指定执行时间**（尚未执行）
> 日期：2026-12-17
> 目标主机：Kylin V11，192.168.12.26（原 .58），2 × MetaX N260（演练以 root 登录，`~/dct-ai` 即 root 主目录下的 `dct-ai`）

## 0. 原则

- 只动本栈：网关、TTS、ASR；不动平台 PM2 应用、FastGPT、vLLM 容器和 GPU0 服务。
- 全程不用 `pm2 save/resurrect/kill/delete all/update/startup`。
- 模型、镜像、扩展保留，不重复下载。

## 1. 删除范围（分三层）

| 层 | 内容 | 大小 | 建议 |
|---|---|---|---|
| A 服务 | PM2 `nanobot-gateway`、`nanobot-tts`；`nanobot-gateway.service`、`nanobot-tts.service`；容器 `qwen3-asr` | — | **必删** |
| B 程序 | `/opt/nanobot-tts-linux-x64-metax-v0.4.2`、`/opt/nanobot-asr-linux-x64-metax-v0.4.2`、`~/dct-ai` | 13G + 45M + 824M | **建议删**，从交付包重装 |
| C 数据/资产 | `~/dct-ai/data`（config、workspace、sessions）；`/data/models/Qwen3-ASR-0.6B`；厂商镜像；用户电脑上的扩展 | 1.8G 模型等 | **保留**，数据先备份 |

## 2. 备份（删除前）

```bash
mkdir -p /root/backups
tar -czf /root/backups/dct-ai-$(date +%Y%m%d-%H%M%S).tar.gz -C /root dct-ai
pm2 jlist > /root/backups/pm2-before.json
firewall-cmd --list-all > /root/backups/firewall-before.txt
```

保留在主机上的资产：ASR 模型 `/data/models/Qwen3-ASR-0.6B`、厂商镜像、交付包 tar。

## 3. 删除步骤

```bash
# 只删自己的应用与单元
pm2 delete nanobot-gateway nanobot-tts
systemctl disable --now nanobot-gateway.service nanobot-tts.service
rm -f /etc/systemd/system/nanobot-gateway.service /etc/systemd/system/nanobot-tts.service
systemctl daemon-reload
docker rm -f qwen3-asr
rm -rf /opt/nanobot-tts-linux-x64-metax-v0.4.2 /opt/nanobot-asr-linux-x64-metax-v0.4.2 ~/dct-ai
```

执行前后各记录一次 `pm2 ls`，确认其他平台应用状态不变。

## 4. 重装步骤

1. 把最终交付包 `nanobot-delivery-v0.4.2.tar.gz` 传到**磁盘目录**（如 `/root/`，不要 `/tmp`，它是 tmpfs）。校验 SHA-256 `23b0e39f0e01c71dc24000373980f979c6d3ad0859f94f73964df6888246f71c` 后解压。
2. 主程序：`bash install.sh ~/dct-ai`，数据目录 `~/dct-ai/data`。
3. 配置 `config.json`：网关 `0.0.0.0:18790`、WebSocket `192.168.12.26:8765`、模型 provider、转写指向 `http://localhost:9100/v1`。
4. TTS：解压 TTS 包到 `/opt`，`TTS_HOST=0.0.0.0 ./install-voice.sh tts install`（扩展在另一台电脑时需要局域网）。
5. ASR：解压 ASR 包，`./start-asr.sh start`（模型与镜像已在主机上）。
6. 网关常驻：`./install-voice.sh gateway install`。
7. 本次为全新开始：不恢复备份中的 workspace/sessions（备份仍保留，供回滚）。

## 5. 验证清单

- `curl http://127.0.0.1:18790/health` → ok
- `curl http://192.168.12.26:8765/webui/bootstrap` → 200
- TTS `/health` + 短句合成
- ASR 转写返回正确中文
- 网关转写链路（内嵌 Python 调用）
- 扩展点播有声、语音输入有文字
- `pm2 ls` 只新增本栈应用；GPU1 占用合理

## 6. 回滚

- 数据：第 2 节的 tar 备份可直接解回。
- 程序：交付包可重复解压；`/opt` 目录可重建。
- 最坏情况：恢复备份的 `dct-ai` 目录，用旧包重新 `pm2 start`。

## 7. 影响与耗时

- 语音服务中断约 30–45 分钟（含 8.2 GB 传输、TTS 解压、ASR 冷启动 4–5 分钟）。
- 平台应用、FastGPT、vLLM 不受影响。
- 需要 root 权限。

## 8. 已确认的决策（2026-12-17）

1. **数据**：全新开始。`~/dct-ai/data` 不恢复（删除前仍会按第 2 节备份，仅用于回滚）。
2. **扩展地址**：继续使用 `192.168.12.26:8765` 与 `http://192.168.12.26:8081`。
3. **TTS 绑定**：保持局域网 `TTS_HOST=0.0.0.0`。
4. **执行时间**：等待用户指定，指定前不执行。
