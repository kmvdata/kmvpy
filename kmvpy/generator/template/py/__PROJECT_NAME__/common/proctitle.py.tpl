"""进程标题设置：让 ps / top 显示业务可辨识的进程名。

设计要点：
- 进程启动最早期调用 set_title()；worker / 子进程用 set_title("<角色>")；
- 应用名默认 __PROJECT_NAME__，可用环境变量 __PROJECT_NAME_UPPER___APP_NAME 覆盖；
- setproctitle 缺失或当前平台不支持时静默降级为 no-op；
- 任何失败只记录日志并返回 None，绝不影响服务启动。

Linux 上 setproctitle 同时更新 argv（/proc/<pid>/cmdline，ps aux、ps -ef）
与 comm（/proc/<pid>/comm，top、ps -o comm）；comm 受内核限制截断 15 字节。
本模块不依赖 FastAPI / DTO / Service / Hub，只做进程级技术设置。
"""

from __future__ import annotations

import logging
import os
from typing import Any, Final

_log = logging.getLogger(__name__)

APP_NAME_ENV: Final = "__PROJECT_NAME_UPPER___APP_NAME"
"""覆盖进程名前缀的环境变量。"""

DEFAULT_APP_NAME: Final = "__PROJECT_NAME__"
"""未显式指定时使用的进程名，与 wheel 名、Python 包名保持一致。"""

_NOENV_ENV: Final = "SPT_NOENV"
"""setproctitle 开关：置位后不覆盖 environ，避免影响后续 os.environ 与子进程。"""

_applied_title: str | None = None


def app_name() -> str:
    """进程名前缀：环境变量 __PROJECT_NAME_UPPER___APP_NAME 优先，未设置或空白时用默认值。"""
    configured = (os.environ.get(APP_NAME_ENV) or "").strip()
    return configured or DEFAULT_APP_NAME


def compose_title(role: str | None = None) -> str:
    """拼出进程标题：role 为空白时只用应用名，否则为 "<应用名> <role>"。"""
    base = app_name()
    cleaned = (role or "").strip()
    return f"{base} {cleaned}" if cleaned else base


def applied_title() -> str | None:
    """本进程最近一次成功设置的标题；未成功设置时为 None。"""
    return _applied_title


def set_title(role: str | None = None) -> str | None:
    """设置当前进程标题，返回实际设置的标题；失败时返回 None。

    role 为 None 或空白表示主进程，标题即应用名；否则拼成 "<应用名> <role>"。
    供入口脚本在导入框架、读取配置之前尽早调用。
    """
    global _applied_title
    title = compose_title(role)
    spt = _load_setproctitle()
    if spt is None:
        _log.debug("setproctitle 不可用，进程标题保持默认: %s", title)
        return None
    try:
        spt.setproctitle(title)
    except Exception:
        _log.exception("设置进程标题失败: %s", title)
        return None
    _applied_title = title
    _log.debug("进程标题已设置: %s (pid=%s)", title, os.getpid())
    return title


def is_spawned_child() -> bool:
    """当前进程是否由 multiprocessing / uvicorn 以 spawn 方式拉起。"""
    try:
        import multiprocessing

        return multiprocessing.parent_process() is not None
    except Exception:
        return False


def mark_worker(role: str = "worker") -> str | None:
    """仅在被 spawn 拉起的子进程里设置角色标题，主进程标题保持不变。

    uvicorn 在 workers / reload 模式下通过 import string 在子进程调用应用工厂，
    工厂内调用本函数即可让 ps 显示 "<应用名> worker"。
    """
    if not is_spawned_child():
        return _applied_title
    return set_title(role)


def _load_setproctitle() -> Any | None:
    """惰性导入 setproctitle；未安装或平台不支持时返回 None。"""
    # 本项目的标题很短（不带冗长的 argv / 环境变量），关闭 environ 覆盖即可满足需求，
    # 同时避免启动早期改写 environ 影响 __CONFIG_ENV_VAR__ 等变量的后续读写。
    os.environ.setdefault(_NOENV_ENV, "1")
    try:
        import setproctitle  # type: ignore[import-not-found]
    except Exception:
        return None
    return setproctitle
