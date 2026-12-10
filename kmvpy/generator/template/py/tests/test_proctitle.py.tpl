# coding: utf-8
"""进程标题设置的单元测试：不启动服务，也不改动测试进程的真实标题。

运行方式（在 __PY_PROJECT_NAME__ 下，使用已激活的 Conda 环境解释器）：

    PYTHONPATH=. python -m unittest discover -s tests -p "test_proctitle.py"

setproctitle 未安装时这些用例仍应通过：加载器可注入，缺失即降级。
"""

import os
import unittest
from unittest import mock

from __PROJECT_NAME__.common import proctitle


class _RecordingSetproctitle:
    """记录被设置的标题，避免测试真的修改自身进程标题。"""

    def __init__(self) -> None:
        self.titles: list[str] = []

    def setproctitle(self, title: str) -> None:
        self.titles.append(title)


class _BrokenSetproctitle:
    """模拟内核 / 平台拒绝改标题。"""

    def setproctitle(self, title: str) -> None:
        raise OSError("prctl failed")


def _without_app_name_env():
    """临时移除 __PROJECT_NAME_UPPER___APP_NAME，保证断言与运行环境无关。"""
    patcher = mock.patch.dict(os.environ, {}, clear=False)
    patcher.start()
    os.environ.pop(proctitle.APP_NAME_ENV, None)
    return patcher


class ComposeTitleTest(unittest.TestCase):
    """标题拼接与默认应用名。"""

    def test_default_title_is_app_name(self) -> None:
        patcher = _without_app_name_env()
        try:
            self.assertEqual(proctitle.compose_title(), proctitle.DEFAULT_APP_NAME)
        finally:
            patcher.stop()

    def test_role_is_appended(self) -> None:
        patcher = _without_app_name_env()
        try:
            self.assertEqual(
                proctitle.compose_title("worker"),
                f"{proctitle.DEFAULT_APP_NAME} worker",
            )
        finally:
            patcher.stop()

    def test_blank_role_falls_back_to_app_name(self) -> None:
        patcher = _without_app_name_env()
        try:
            self.assertEqual(proctitle.compose_title(None), proctitle.DEFAULT_APP_NAME)
            self.assertEqual(proctitle.compose_title("   "), proctitle.DEFAULT_APP_NAME)
        finally:
            patcher.stop()

    def test_env_override(self) -> None:
        with mock.patch.dict(os.environ, {proctitle.APP_NAME_ENV: "abc-api"}):
            self.assertEqual(proctitle.compose_title(), "abc-api")
            self.assertEqual(proctitle.compose_title("worker"), "abc-api worker")

    def test_blank_env_uses_default(self) -> None:
        with mock.patch.dict(os.environ, {proctitle.APP_NAME_ENV: "  "}):
            self.assertEqual(proctitle.compose_title(), proctitle.DEFAULT_APP_NAME)


class SetTitleTest(unittest.TestCase):
    """set_title 的降级与异常安全。"""

    def test_missing_setproctitle_is_noop(self) -> None:
        with mock.patch.object(proctitle, "_load_setproctitle", return_value=None):
            self.assertIsNone(proctitle.set_title())

    def test_title_is_applied(self) -> None:
        recorder = _RecordingSetproctitle()
        patcher = _without_app_name_env()
        try:
            with mock.patch.object(proctitle, "_load_setproctitle", return_value=recorder):
                title = proctitle.set_title("worker")
        finally:
            patcher.stop()
        self.assertEqual(title, f"{proctitle.DEFAULT_APP_NAME} worker")
        self.assertEqual(recorder.titles, [title])

    def test_platform_failure_is_swallowed(self) -> None:
        with mock.patch.object(
            proctitle, "_load_setproctitle", return_value=_BrokenSetproctitle()
        ):
            self.assertIsNone(proctitle.set_title("worker"))


class MarkWorkerTest(unittest.TestCase):
    """只有被 spawn 的子进程才改成 worker 标题。"""

    def test_main_process_is_not_renamed(self) -> None:
        recorder = _RecordingSetproctitle()
        with mock.patch.object(proctitle, "is_spawned_child", return_value=False):
            with mock.patch.object(proctitle, "_load_setproctitle", return_value=recorder):
                proctitle.mark_worker("worker")
        self.assertEqual(recorder.titles, [])

    def test_spawned_child_is_renamed(self) -> None:
        recorder = _RecordingSetproctitle()
        with mock.patch.object(proctitle, "is_spawned_child", return_value=True):
            with mock.patch.object(proctitle, "_load_setproctitle", return_value=recorder):
                proctitle.mark_worker("worker")
        self.assertEqual(len(recorder.titles), 1)
        self.assertTrue(recorder.titles[0].endswith(" worker"))


if __name__ == "__main__":
    unittest.main()
