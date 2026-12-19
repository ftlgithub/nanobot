"""Assembly for the installer WebUI server: args -> dependencies -> serve."""

import argparse
import os
import signal
import socket
import sys
import tempfile
import threading

from .auth import Auth
from .http import InstallerHTTPServer, RequestLog
from .state import PageState
from .task import Driver, TaskRunner, TaskSlot

HERE = os.path.dirname(os.path.abspath(__file__))
PACKAGING_DIR = os.path.dirname(os.path.dirname(HERE))


def parse_args(argv):
    parser = argparse.ArgumentParser(prog="installer-webui", description="安装向导 WebUI 服务")
    parser.add_argument("--bind", default="0.0.0.0", help="绑定地址（默认 0.0.0.0）")
    parser.add_argument("--port", type=int, default=8090, help="监听端口（默认 8090，0 为随机空闲端口）")
    parser.add_argument("--keep-alive", action="store_true", help="会话不因空闲而过期")
    parser.add_argument("--static-dir", default=os.path.join(os.path.dirname(HERE), "app"), help="静态资源目录")
    parser.add_argument("--log-file", default="", help="请求日志路径（默认写到临时目录）")
    parser.add_argument("--idle-timeout", type=float, default=900.0, help="会话空闲超时秒数")
    args = parser.parse_args(argv)
    if not 0 <= args.port <= 65535:
        parser.error("--port 必须在 0-65535 之间")
    return args


def _url_host(host):
    return "[%s]" % host if ":" in host else host


def _addresses(host):
    """Addresses a browser on this machine could use for the bind address."""
    if host not in ("0.0.0.0", "::", ""):
        return [host]
    found = []
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
            probe.connect(("10.255.255.255", 1))
            found.append(probe.getsockname()[0])
    except OSError:
        pass
    try:
        found.extend(socket.gethostbyname_ex(socket.gethostname())[2])
    except OSError:
        pass
    found.append("127.0.0.1")
    unique = []
    for address in found:
        if address not in unique:
            unique.append(address)
    return unique


def print_banner(host, port, token, log_path, addresses):
    lines = ["安装向导 WebUI 已启动"]
    for address in addresses:
        lines.append("  访问地址: http://%s:%d/?token=%s" % (_url_host(address), port, token))
    lines.append("  提示: 链接中的 token 只能使用一次，请用打开它的同一个浏览器继续操作；Ctrl+C 停止服务。")
    if host in ("0.0.0.0", "::"):
        lines.append("  警告: 已绑定 %s，局域网内任何主机都能访问；仅限可信内网，切勿暴露到公网。" % host)
    lines.append("  日志: %s" % log_path)
    loopback = "127.0.0.1" if "127.0.0.1" in addresses else addresses[0]
    lines.append("READY http://%s:%d/?token=%s" % (_url_host(loopback), port, token))
    print("\n".join(lines), flush=True)


def main(argv=None):
    args = parse_args(argv)
    token = os.environ.pop("INSTALLER_WEBUI_TOKEN", "")
    if not token:
        print("installer-webui: 缺少 INSTALLER_WEBUI_TOKEN（请用 start-installer-webui.sh 启动）", file=sys.stderr)
        return 2
    driver_bin = os.environ.get("INSTALL_STACK_BIN") or os.path.join(PACKAGING_DIR, "install-stack.sh")
    if not os.path.isfile(driver_bin) or not os.access(driver_bin, os.X_OK):
        print("installer-webui: 驱动脚本不存在或不可执行：%s（可用 INSTALL_STACK_BIN 指定）" % driver_bin, file=sys.stderr)
        return 2
    try:
        log_path = args.log_file or os.path.join(tempfile.mkdtemp(prefix="installer-webui-"), "server.log")
        log = RequestLog(log_path)
    except OSError as exc:
        print("installer-webui: 无法打开请求日志：%s" % exc, file=sys.stderr)
        return 1
    addresses = _addresses(args.bind)
    slot = TaskSlot()
    holder = {}

    def on_task_finish(_snapshot):
        if not args.keep_alive:
            server = holder.get("server")
            if server is not None:
                server.request_shutdown()

    runner = TaskRunner(driver_bin, slot, on_finish=on_task_finish)
    try:
        httpd = InstallerHTTPServer(
            (args.bind, args.port),
            auth=Auth(token, idle_timeout=None if args.keep_alive else args.idle_timeout),
            state=PageState(),
            tasks=slot,
            runner=runner,
            driver=Driver(driver_bin),
            static_dir=args.static_dir,
            log=log,
            allowed_hosts=set(addresses) | {"localhost", "127.0.0.1", "::1"},
        )
    except OSError as exc:
        log.close()
        print("installer-webui: 无法监听 %s:%s：%s" % (args.bind, args.port, exc), file=sys.stderr)
        return 1
    holder["server"] = httpd

    stop_idle = threading.Event()

    def idle_watchdog():
        timeout = args.idle_timeout
        interval = max(0.05, min(1.0, timeout / 4.0))
        while not stop_idle.wait(interval):
            if httpd.idle_seconds() >= timeout:
                httpd.request_shutdown()
                return

    def handle_sigterm(_signum, _frame):
        raise KeyboardInterrupt

    if not args.keep_alive:
        threading.Thread(target=idle_watchdog, name="installer-idle", daemon=True).start()
    try:
        signal.signal(signal.SIGTERM, handle_sigterm)
    except (ValueError, OSError):
        pass
    try:
        print_banner(args.bind, httpd.server_port, token, log_path, addresses)
        httpd.serve_forever(poll_interval=0.2)
    except KeyboardInterrupt:
        pass
    finally:
        stop_idle.set()
        httpd.server_close()
        runner.shutdown()
        log.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
