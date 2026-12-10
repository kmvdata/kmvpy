#!/usr/bin/env python
"""biu 本地 develop/config.yaml 的 JWT 证书自检与旧证书配置清理。

用法::

    python biu_develop_jwt_keys.py check <config.yaml>
    python biu_develop_jwt_keys.py prune <config.yaml>

check 输出配置引用但不存在的证书文件（每行一条；全部存在时无输出）。
prune 删除 auth_config.<role>.jwt.public_keys 中 kid 不是 active_kid 的条目，
只保留最新证书配置；其余内容按原文逐行保留，不做 YAML 重新序列化。

证书路径相对 config.yaml 所在目录解析；两个子命令都不联网、不生成证书。
退出码: 0 成功；2 用法错误或配置无法解析。
"""

import os
import re
import sys

ROLES = ("user", "admin")
_USAGE = "用法: biu_develop_jwt_keys.py check|prune <config.yaml>"


def _die(message):
    print(message, file=sys.stderr)
    raise SystemExit(2)


def _load_yaml(path):
    try:
        import yaml
    except ModuleNotFoundError:
        _die("缺少 PyYAML：请在当前 Conda 环境执行 python -m pip install pyyaml")
    try:
        with open(path, encoding="utf-8") as handle:
            data = yaml.safe_load(handle)
    except OSError as exc:
        _die(f"无法读取配置 {path}: {exc}")
    except yaml.YAMLError as exc:
        _die(f"配置不是合法 YAML {path}: {exc}")
    return data if isinstance(data, dict) else {}


def _jwt_blocks(config):
    auth_config = config.get("auth_config")
    if not isinstance(auth_config, dict):
        return []
    blocks = []
    for role in ROLES:
        role_config = auth_config.get(role)
        if not isinstance(role_config, dict):
            continue
        jwt = role_config.get("jwt")
        if isinstance(jwt, dict):
            blocks.append((role, jwt))
    return blocks


def _resolve(base_dir, raw):
    if not isinstance(raw, str) or not raw.strip():
        return None
    path = os.path.expanduser(raw.strip())
    if not os.path.isabs(path):
        path = os.path.join(base_dir, path)
    return os.path.normpath(path)


def cmd_check(config_path):
    config = _load_yaml(config_path)
    base_dir = os.path.dirname(os.path.abspath(config_path))
    missing = []
    for role, jwt in _jwt_blocks(config):
        private_key = _resolve(base_dir, jwt.get("private_key_path"))
        if private_key is None:
            missing.append(f"{role}: jwt.private_key_path 未配置")
        elif not os.path.isfile(private_key):
            missing.append(f"{role}: 私钥不存在 {private_key}")
        public_keys = jwt.get("public_keys")
        if not isinstance(public_keys, list):
            continue
        for entry in public_keys:
            if not isinstance(entry, dict):
                continue
            kid = str(entry.get("kid") or "?").strip() or "?"
            public_key = _resolve(base_dir, entry.get("public_key_path"))
            if public_key is None:
                missing.append(f"{role}: kid={kid} 未配置 public_key_path")
            elif not os.path.isfile(public_key):
                missing.append(f"{role}: 公钥不存在 kid={kid} {public_key}")
    if missing:
        print("\n".join(missing))
    return 0


def _indent(text):
    return len(text) - len(text.lstrip(" "))


def _find_public_keys_block(lines, role):
    """定位 auth_config.<role>.jwt.public_keys 块；返回 (起始行, 结束行, 块缩进)。"""
    target = ("auth_config", role, "jwt", "public_keys")
    stack = []
    for index, text in enumerate(lines):
        stripped = text.strip()
        if not stripped or stripped.startswith("#"):
            continue
        indent = _indent(text)
        while stack and stack[-1][0] >= indent:
            stack.pop()
        if stripped.startswith("-") or ":" not in stripped:
            continue
        key = stripped.split(":", 1)[0].strip()
        path = tuple(item for _, item in stack) + (key,)
        if path == target:
            end = len(lines)
            for follow in range(index + 1, len(lines)):
                follow_text = lines[follow]
                if not follow_text.strip():
                    continue
                follow_indent = _indent(follow_text)
                if follow_indent < indent:
                    end = follow
                    break
                if follow_indent == indent and not follow_text.strip().startswith("-"):
                    end = follow
                    break
            return index, end, indent
        stack.append((indent, key))
    return None


def _public_key_items(lines, start, end):
    """把 public_keys 列表切成条目；返回 [(起始行, 结束行, kid, public_key_path)]。

    YAML 列表项的缩进可以与父键相同，也可以更深，这里按首个条目行的实际缩进判定。
    """
    spans = []
    current = None
    dash_indent = None
    for index in range(start, end):
        text = lines[index]
        if not text.strip() or not text.strip().startswith("-"):
            continue
        indent = _indent(text)
        if dash_indent is None:
            dash_indent = indent
        if indent == dash_indent:
            if current is not None:
                spans.append((current, index))
            current = index
    if current is not None:
        spans.append((current, end))

    items = []
    for span_start, span_end in spans:
        body = "".join(lines[span_start:span_end])
        kid_match = re.search(r"\bkid\s*:\s*([^\s#]+)", body)
        path_match = re.search(r"\bpublic_key_path\s*:\s*([^\s#]+)", body)
        kid = kid_match.group(1).strip("'\"") if kid_match else ""
        key_path = path_match.group(1).strip("'\"") if path_match else ""
        items.append((span_start, span_end, kid, key_path))
    return items


def cmd_prune(config_path):
    config = _load_yaml(config_path)
    active_kids = {}
    for role, jwt in _jwt_blocks(config):
        active_kids[role] = str(jwt.get("active_kid") or "").strip()
    if not active_kids:
        return 0

    try:
        with open(config_path, encoding="utf-8") as handle:
            lines = handle.readlines()
    except OSError as exc:
        _die(f"无法读取配置 {config_path}: {exc}")
    original = list(lines)

    for role in ROLES:
        if role not in active_kids:
            continue
        block = _find_public_keys_block(lines, role)
        if block is None:
            continue
        start, end, item_indent = block
        if lines[start].split(":", 1)[1].strip():
            print(f"{role}: public_keys 不是逐条列表，跳过旧证书清理", file=sys.stderr)
            continue
        items = _public_key_items(lines, start + 1, end)
        if not items:
            continue
        active_kid = active_kids[role]
        if not any(item[2] == active_kid for item in items):
            print(
                f"{role}: public_keys 中找不到 active_kid={active_kid or '(空)'} 的条目，跳过旧证书清理",
                file=sys.stderr,
            )
            continue
        if all(item[2] == active_kid for item in items):
            continue

        rebuilt = [lines[start]]
        for span_start, span_end, kid, key_path in items:
            if kid == active_kid:
                rebuilt.extend(lines[span_start:span_end])
                continue
            print(f"{role}: 已移除旧证书配置 kid={kid or '?'} public_key_path={key_path or '(未配置)'}")
        lines[start:end] = rebuilt

    if lines == original:
        return 0

    tmp_path = f"{config_path}.tmp-{os.getpid()}"
    try:
        with open(tmp_path, "w", encoding="utf-8") as handle:
            handle.writelines(lines)
        os.replace(tmp_path, config_path)
    except OSError as exc:
        try:
            os.remove(tmp_path)
        except OSError:
            pass
        _die(f"无法写回配置 {config_path}: {exc}")
    return 0


def main(argv):
    if len(argv) != 3 or argv[1] not in ("check", "prune"):
        print(_USAGE, file=sys.stderr)
        return 2
    config_path = argv[2]
    if not os.path.isfile(config_path):
        _die(f"配置不存在: {config_path}")
    if argv[1] == "check":
        return cmd_check(config_path)
    return cmd_prune(config_path)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
