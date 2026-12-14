#!/usr/bin/env python3
"""
SCRAFT Local Bridge (FigCraft -> Roblox Studio)
================================================
Features:
- Connects to FigCraft app (127.0.0.1:9123 via figcraft-cli MCP).
- Classifies layer roles (FRAME / BAKE BG / BUTTON / IMAGE) & extracts [_tag] suffixes.
- Smart BAKE BG isolation (hides interactive children as 1 batch, exports @2x PNG, undoes).
- SHA-256 content-hash deduplication cache (cache/asset_map.json).
- Parallel Roblox Open Cloud Assets v1 upload (ThreadPoolExecutor, assetType="Image").
- Public Open-Use auto-grant via PATCH /asset-permissions-api/v1/assets/permissions (subjectType="All").
- Serves normalized UI AST, wireframe preview, skin assets, and config on http://127.0.0.1:8765.
"""

from __future__ import annotations

import hashlib
import json
import mimetypes
import os
import re
import shutil
import subprocess
import threading
import time
import urllib.error
import urllib.request
import uuid
from concurrent.futures import ThreadPoolExecutor, as_completed
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

BASE_DIR = Path(__file__).resolve().parent
CACHE_DIR = BASE_DIR / "cache"
EXPORT_DIR = CACHE_DIR / "exports"
CACHE_FILE = CACHE_DIR / "asset_map.json"
CONFIG_FILE = CACHE_DIR / "config.json"
SKIN_DIR = BASE_DIR / "skin_cache"
SKIN_MAP_FILE = BASE_DIR / "skin_assets.json"

FIGCRAFT_PORT = int(os.environ.get("FIGCRAFT_PORT", "9123"))
BRIDGE_PORT = int(os.environ.get("FIGCRAFT_BRIDGE_PORT", "8765"))

RASTER_TYPES = {"VECTOR", "BOOLEAN_OPERATION", "STAR", "POLYGON", "LINE"}
FX_NAME_HINTS = ("halftone", "diag", "spark", "subtract", "glow", "halo", "shadow", "rays", "glint", "shine", "masked", "interior", "backdrop", "bracket", "fx")
TAG_SUFFIX_RE = re.compile(r"\s*\[([^\]]+)\]\s*$")
KNOWN_TAGS = (
    "_popin", "_zoomin", "_slideup", "_dropin", "_slideleft", "_slideright", "_fadein", "_cascade", "_flipin", "_elasticin", "_expandx", "_expandy",
    "_3dpress", "_gleam", "_lean", "_tiltleft", "_jump", "_wobble", "_glow", "_brighten", "_burst", "_ripple", "_shake", "_smooth",
    "_float", "_breathe", "_pulse", "_sway", "_glowloop", "_shimmer", "_spin", "_bobble", "_jellyidle",
    "_popout", "_zoomout", "_slidedown", "_slideout", "_slideoutleft", "_fadeout", "_shrink", "_flipout", "_close",
)


def find_figcraft_cli() -> str:
    if os.environ.get("FIGCRAFT_CLI"):
        return os.environ["FIGCRAFT_CLI"]
    found = shutil.which("figcraft-cli") or shutil.which("figcraft-cli.exe")
    if found:
        return found
    for cand in (
        r"C:\Program Files\ArtCraft\FigCraft\figcraft-cli.exe",
        str(Path.home() / "AppData" / "Local" / "ArtCraft" / "FigCraft" / "figcraft-cli.exe"),
        "/Applications/FigCraft.app/Contents/MacOS/figcraft-cli",
        "/usr/local/bin/figcraft-cli",
    ):
        if Path(cand).exists():
            return cand
    return "figcraft-cli"


class FigCraftClient:
    """JSON-RPC stdio client attached to the active FigCraft app."""

    def __init__(self, port: int = FIGCRAFT_PORT):
        startupinfo = None
        if os.name == "nt":
            startupinfo = subprocess.STARTUPINFO()
            startupinfo.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        self.proc = subprocess.Popen(
            [find_figcraft_cli(), "mcp", "--attach", str(port)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
            bufsize=1,
            startupinfo=startupinfo,
        )
        self.req_id = 0
        self._rpc(
            "initialize",
            {
                "protocolVersion": "2024-11-05",
                "capabilities": {},
                "clientInfo": {"name": "scraft-bridge", "version": "2.0"},
            },
        )
        self._notify("notifications/initialized", {})

    def _notify(self, method: str, params: dict[str, Any]) -> None:
        assert self.proc.stdin is not None
        self.proc.stdin.write(json.dumps({"jsonrpc": "2.0", "method": method, "params": params}) + "\n")
        self.proc.stdin.flush()

    def _rpc(self, method: str, params: dict[str, Any]) -> dict[str, Any]:
        assert self.proc.stdin is not None and self.proc.stdout is not None
        self.req_id += 1
        rid = self.req_id
        self.proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": rid, "method": method, "params": params}) + "\n")
        self.proc.stdin.flush()
        while True:
            line = self.proc.stdout.readline()
            if not line:
                err = self.proc.stderr.read() if self.proc.stderr else ""
                raise RuntimeError(f"FigCraft CLI EOF during {method}: {err}")
            line = line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
            except json.JSONDecodeError:
                continue
            if msg.get("id") == rid:
                if "error" in msg:
                    raise RuntimeError(str(msg["error"]))
                return msg.get("result", {})

    def call(self, name: str, arguments: dict[str, Any]) -> Any:
        res = self._rpc("tools/call", {"name": name, "arguments": arguments})
        text = "\n".join(c.get("text", "") for c in res.get("content", []) if c.get("type") == "text").strip()
        if res.get("isError"):
            raise RuntimeError(text or f"Tool {name} failed")
        try:
            return json.loads(text)
        except json.JSONDecodeError:
            return {"raw": text}

    def close(self) -> None:
        try:
            self.proc.terminate()
            self.proc.wait(timeout=2)
        except Exception:
            pass


class BridgeConfig:
    """Persists Open Cloud credentials & Scraft preferences."""

    def __init__(self, path: Path = CONFIG_FILE):
        self.path = path
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()
        self.data: dict[str, Any] = {
            "apiKey": os.environ.get("ROBLOX_API_KEY", "").strip(),
            "creatorType": "group" if os.environ.get("ROBLOX_GROUP_ID") else "user",
            "creatorId": (os.environ.get("ROBLOX_GROUP_ID") or os.environ.get("ROBLOX_USER_ID") or "").strip(),
            "universeId": os.environ.get("ROBLOX_UNIVERSE_ID", "").strip(),
            "makeOpenUseOnUpload": True,
        }
        if self.path.exists():
            try:
                saved = json.loads(self.path.read_text(encoding="utf-8"))
                if isinstance(saved, dict):
                    self.data.update({k: v for k, v in saved.items() if v is not None})
            except Exception:
                pass

    def update(self, patch: dict[str, Any]) -> dict[str, Any]:
        with self._lock:
            for k in ("apiKey", "creatorType", "creatorId", "universeId", "makeOpenUseOnUpload"):
                if k in patch and patch[k] is not None:
                    if k == "apiKey" and str(patch[k]).startswith("••"):
                        continue
                    self.data[k] = patch[k]
            self.path.write_text(json.dumps(self.data, indent=2), encoding="utf-8")
            return self.public_view()

    def public_view(self) -> dict[str, Any]:
        key = str(self.data.get("apiKey") or "")
        masked = ("••••" + key[-4:]) if len(key) >= 6 else ("••••" if key else "")
        return {
            "hasApiKey": bool(key),
            "apiKeyMasked": masked,
            "creatorType": self.data.get("creatorType", "user"),
            "creatorId": str(self.data.get("creatorId") or ""),
            "universeId": str(self.data.get("universeId") or ""),
            "makeOpenUseOnUpload": bool(self.data.get("makeOpenUseOnUpload", True)),
        }


class AssetCache:
    """Thread-safe SHA-256 -> rbxassetid:// mapping."""

    def __init__(self, path: Path = CACHE_FILE):
        self.path = path
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()
        self._mtime = 0.0
        self.data: dict[str, str] = {}
        self._reload_if_needed()

    def _reload_if_needed(self) -> None:
        if self.path.exists():
            mt = self.path.stat().st_mtime
            if mt > self._mtime:
                try:
                    self.data = json.loads(self.path.read_text(encoding="utf-8"))
                    self._mtime = mt
                except Exception:
                    pass

    def get(self, digest: str) -> str | None:
        with self._lock:
            self._reload_if_needed()
            return self.data.get(digest)

    def put_many(self, items: dict[str, str]) -> None:
        if not items:
            return
        with self._lock:
            self.data.update(items)
            self.path.write_text(json.dumps(self.data, indent=2), encoding="utf-8")


def encode_multipart(fields: dict[str, str], file_field: str, file_path: Path) -> tuple[bytes, str]:
    boundary = f"----ScraftBoundary{uuid.uuid4().hex}"
    parts: list[bytes] = []
    for k, v in fields.items():
        parts.append(
            f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode("utf-8")
        )
    mime = mimetypes.guess_type(file_path.name)[0] or "application/octet-stream"
    parts.append(
        (
            f'--{boundary}\r\n'
            f'Content-Disposition: form-data; name="{file_field}"; filename="{file_path.name}"\r\n'
            f'Content-Type: {mime}\r\n\r\n'
        ).encode("utf-8")
        + file_path.read_bytes()
        + b"\r\n"
    )
    parts.append(f"--{boundary}--\r\n".encode("utf-8"))
    return b"".join(parts), f"multipart/form-data; boundary={boundary}"


class RobloxCloudClient:
    """Handles Roblox Open Cloud Assets v1 upload + Public Open-Use batch grants."""

    API_BASE = "https://apis.roblox.com"

    def __init__(self, cfg: dict[str, Any]):
        self.api_key = str(cfg.get("apiKey") or "").strip()
        self.creator_type = str(cfg.get("creatorType") or "user").lower()
        self.creator_id = str(cfg.get("creatorId") or "").strip()
        self.universe_id = str(cfg.get("universeId") or "").strip()

    @property
    def enabled(self) -> bool:
        return bool(self.api_key and self.creator_id)

    def _request_json(self, method: str, url: str, data: bytes | None = None, headers: dict[str, str] | None = None, timeout: float = 30.0) -> dict[str, Any]:
        req_headers = {"x-api-key": self.api_key}
        if headers:
            req_headers.update(headers)
        for attempt in range(5):
            req = urllib.request.Request(url, data=data, method=method, headers=req_headers)
            try:
                with urllib.request.urlopen(req, timeout=timeout) as resp:
                    raw = resp.read().decode("utf-8")
                    return json.loads(raw) if raw else {}
            except urllib.error.HTTPError as err:
                if err.code in (429, 500, 502, 503, 504) and attempt < 4:
                    time.sleep(1.0 * (2 ** attempt))
                    continue
                try:
                    body = err.read().decode("utf-8", errors="replace")
                except Exception:
                    body = str(err)
                raise RuntimeError(f"HTTP {err.code} on {url}: {body}") from err
            except (urllib.error.URLError, ConnectionResetError, TimeoutError, OSError) as err:
                if attempt < 4:
                    time.sleep(1.0 * (2 ** attempt))
                    continue
                raise RuntimeError(f"Network error on {url}: {err}") from err
        raise RuntimeError(f"Failed request to {url}")

    def upload_image(self, file_path: Path, display_name: str) -> tuple[str, int]:
        creator = {"groupId": self.creator_id} if self.creator_type == "group" else {"userId": self.creator_id}
        req_meta = {
            "assetType": "Image",
            "displayName": (re.sub(r"[^A-Za-z0-9 _-]", "", display_name)[:48] or "ScraftAsset"),
            "description": "Auto-uploaded by SCRAFT FigCraft-to-Roblox Plugin",
            "creationContext": {"creator": creator},
        }
        body, content_type = encode_multipart({"request": json.dumps(req_meta)}, "fileContent", file_path)
        op = self._request_json(
            "POST",
            f"{self.API_BASE}/assets/v1/assets",
            data=body,
            headers={"Content-Type": content_type},
        )
        if op.get("done") and op.get("response", {}).get("assetId"):
            aid = int(op["response"]["assetId"])
            return f"rbxassetid://{aid}", aid
        op_path = op.get("path") or f"operations/{op['operationId']}"
        return self._poll_operation(op_path)

    def _poll_operation(self, op_path: str, timeout_s: float = 45.0) -> tuple[str, int]:
        deadline = time.monotonic() + timeout_s
        delay = 0.8
        url = f"{self.API_BASE}/assets/v1/{op_path.lstrip('/')}"
        while time.monotonic() < deadline:
            data = self._request_json("GET", url, timeout=15.0)
            if data.get("done"):
                if "error" in data:
                    raise RuntimeError(f"Asset upload failed: {data['error']}")
                aid = data.get("response", {}).get("assetId")
                if not aid:
                    raise RuntimeError(f"Upload completed without assetId: {data}")
                return f"rbxassetid://{aid}", int(aid)
            time.sleep(delay)
            delay = min(delay * 1.4, 3.5)
        raise TimeoutError(f"Operation timed out: {op_path}")

    def grant_public_open_use(self, asset_ids: list[int]) -> dict[str, Any]:
        if not asset_ids or not self.api_key:
            return {"successAssetIds": [], "errors": []}
        unique_ids = sorted(set(int(a) for a in asset_ids if int(a) > 0))
        payload = {
            "subjectType": "All",
            "subjectId": "",
            "action": "Use",
            "requests": [{"assetId": aid, "grantToDependencies": False} for aid in unique_ids],
        }
        return self._request_json(
            "PATCH",
            f"{self.API_BASE}/asset-permissions-api/v1/assets/permissions",
            data=json.dumps(payload).encode("utf-8"),
            headers={"Content-Type": "application/json"},
        )


def parse_tags_and_name(raw_name: str) -> tuple[str, list[str]]:
    tags: list[str] = []
    match = TAG_SUFFIX_RE.search(raw_name or "")
    if match:
        token_blob = match.group(1).lower()
        for tag in KNOWN_TAGS:
            if tag in token_blob:
                tags.append(tag)
        clean = TAG_SUFFIX_RE.sub("", raw_name).strip()
        return clean or raw_name, tags
    return raw_name or "Layer", tags


def is_fx_node(node: dict[str, Any]) -> bool:
    ntype = str(node.get("type", "")).upper()
    lname = str(node.get("name") or "").lower()
    if ntype in RASTER_TYPES or ntype == "ELLIPSE" or node.get("isMask"):
        return True
    return any(h in lname for h in FX_NAME_HINTS)


def is_complex_frame(node: dict[str, Any]) -> bool:
    """True when a Frame uses visual features Roblox Frame/UIGradient cannot draw natively."""
    effects = [e for e in (node.get("effects") or []) if isinstance(e, dict) and e.get("visible", True)]
    if effects:
        return True
    fills = [f for f in (node.get("fills") or []) if isinstance(f, dict) and f.get("visible", True)]
    if len(fills) > 1:
        return True
    for f in fills:
        if "GRADIENT" in str(f.get("type", "")).upper() and str(f.get("kind", "linear")).lower() != "linear":
            return True
        if str(f.get("type", "")).upper() == "IMAGE":
            return True
    cr = node.get("cornerRadius")
    if isinstance(cr, list) and len(set(round(float(x), 1) for x in cr)) > 1:
        return True
    return False


BUTTON_TOKEN_RE = re.compile(
    r"(?:^|[_\-\s])(button|btn|cattab|tab|cta|close|buy|gift|claim|equip|play|cancel|confirm|addfunds)(?:$|[_\-\s\d])",
    re.IGNORECASE,
)


def is_button_node(node: dict[str, Any], tags: list[str]) -> bool:
    raw_name = str(node.get("name") or "")
    lname = raw_name.lower()
    if "switcher" in lname or "container" in lname or "bar" in lname or "panel" in lname:
        return False
    if "button" in lname or "btn" in lname or BUTTON_TOKEN_RE.search(raw_name):
        return True
    if any(t in tags for t in ("_3dpress", "_gleam", "_burst", "_close", "_lean", "_jump")):
        return True
    if node.get("interactions"):
        return True
    return False


def classify_node(node: dict[str, Any], overrides: dict[str, str] | None = None) -> tuple[str, int]:
    nid = str(node["id"])
    if overrides and nid in overrides:
        return overrides[nid], 0

    raw_name = str(node.get("name") or "")
    _, tags = parse_tags_and_name(raw_name)
    ntype = str(node.get("type", "FRAME")).upper()
    children = node.get("children") or []

    if ntype in RASTER_TYPES or node.get("isMask"):
        return "IMAGE", 0

    if ntype in ("FRAME", "RECTANGLE", "GROUP") and is_button_node(node, tags):
        fx_count = sum(1 for c in children if is_fx_node(c))
        return "BUTTON", fx_count

    fills = node.get("fills") or []
    has_img_fill = any(isinstance(f, dict) and str(f.get("type", "")).upper() == "IMAGE" and f.get("visible", True) for f in fills)
    if has_img_fill and not children:
        return "IMAGE", 0

    if ntype in ("FRAME", "RECTANGLE") and not children and is_complex_frame(node):
        return "IMAGE", 0

    if ntype == "FRAME" and children:
        fx_count = sum(1 for c in children if is_fx_node(c))
        has_interactive_or_text = any(
            str(c.get("type", "")).upper() in ("TEXT", "FRAME") and not is_fx_node(c)
            for c in children
        )
        if (fx_count >= 2 or is_complex_frame(node)) and has_interactive_or_text:
            return "BAKE BG", fx_count
        if fx_count >= 3 and not has_interactive_or_text:
            return "IMAGE", fx_count

    return "FRAME", 0


def safe_float(val: Any, default: float = 0.0) -> float:
    if val is None:
        return default
    if isinstance(val, (int, float)):
        return float(val)
    if isinstance(val, (list, tuple)) and val:
        nums = [float(x) for x in val if isinstance(x, (int, float))]
        return max(nums) if nums else default
    try:
        return float(val)
    except (TypeError, ValueError):
        return default


def parse_solid_fill(fills: list[dict[str, Any]] | None) -> tuple[str | None, float]:
    if not fills:
        return None, 1.0
    for f in reversed(fills):
        if not isinstance(f, dict) or not f.get("visible", True):
            continue
        if str(f.get("type", "SOLID")).upper() == "SOLID" and isinstance(f.get("color"), str):
            alpha = safe_float(f.get("opacity", 1.0), 1.0)
            return f["color"][:7], round(1.0 - max(0.0, min(1.0, alpha)), 3)
    return None, 1.0


def parse_gradient(fills: list[dict[str, Any]] | None) -> dict[str, Any] | None:
    if not fills:
        return None
    import math
    for f in reversed(fills):
        if not isinstance(f, dict) or not f.get("visible", True):
            continue
        if "GRADIENT" in str(f.get("type", "")).upper() and f.get("stops"):
            stops = []
            for s in f["stops"]:
                col = s.get("color")
                if isinstance(col, dict):
                    r = round(col.get("r", 1) * 255)
                    g = round(col.get("g", 1) * 255)
                    b = round(col.get("b", 1) * 255)
                    hex_col = f"#{r:02X}{g:02X}{b:02X}"
                else:
                    hex_col = str(col or "#FFFFFF")[:7]
                stops.append({"position": float(s.get("position", 0)), "color": hex_col})
            rot = safe_float(f.get("angle"), 0.0)
            p_from, p_to = f.get("from"), f.get("to")
            if isinstance(p_from, list) and isinstance(p_to, list) and len(p_from) == 2 and len(p_to) == 2:
                dx = float(p_to[0]) - float(p_from[0])
                dy = float(p_to[1]) - float(p_from[1])
                if abs(dx) > 1e-4 or abs(dy) > 1e-4:
                    rot = round(math.degrees(math.atan2(dy, dx)), 2)
            return {"stops": stops, "rotation": rot}
    return None


def get_target_tree(fc: FigCraftClient, target_id: Any = None) -> dict[str, Any]:
    doc = fc.call("inspect_document", {"depth": 1})
    if target_id is None:
        selection = doc.get("selection") or []
        if selection:
            target_id = selection[0]["id"] if isinstance(selection[0], dict) else selection[0]
        else:
            pages = doc.get("pages") or []
            cur_id = doc.get("currentPage")
            cur_page = next((p for p in pages if p.get("id") == cur_id), pages[0] if pages else {})
            children = cur_page.get("children") or []
            if not children:
                raise RuntimeError("Tidak ada layer terpilih dan halaman FigCraft kosong.")
            target_id = children[0]["id"]
    return fc.call("get_node", {"id": target_id, "depth": 16})


def collect_preview(
    node: dict[str, Any],
    fc: FigCraftClient,
    cache: AssetCache,
    cloud: RobloxCloudClient,
    cfg: BridgeConfig,
    overrides: dict[str, str] | None = None,
) -> dict[str, Any]:
    """Builds layer-role rows, normalized wireframe, and 1:1 FigCraft preview image."""
    rows: list[dict[str, Any]] = []
    wireframe: list[dict[str, Any]] = []
    root_w = max(1.0, float(node.get("width", 1)))
    root_h = max(1.0, float(node.get("height", 1)))
    root_abs = node.get("absoluteBounds") or {"x": node.get("x", 0), "y": node.get("y", 0)}
    rx0, ry0 = float(root_abs.get("x", 0)), float(root_abs.get("y", 0))

    def walk(n: dict[str, Any], depth: int) -> None:
        if n.get("visible") is False:
            return
        ntype = str(n.get("type", "")).upper()
        if depth > 0 and is_fx_node(n):
            return

        role, fx_count = classify_node(n, overrides)
        clean_name, tags = parse_tags_and_name(str(n.get("name") or "Layer"))
        display_name = clean_name
        if fx_count > 0 and role == "BAKE BG":
            display_name = f"{clean_name} (+{fx_count} FX)"
        elif tags:
            display_name = f"{clean_name}  [{'_'.join(t.lstrip('_') for t in tags)}]"

        if depth <= 4 and ntype != "TEXT":
            rows.append({
                "id": str(n["id"]),
                "name": display_name,
                "rawName": str(n.get("name") or ""),
                "depth": depth,
                "role": role,
                "tags": tags,
            })

        ab = n.get("absoluteBounds")
        if ab and ntype in ("FRAME", "RECTANGLE") and depth <= 4:
            wireframe.append({
                "x": round((float(ab.get("x", 0)) - rx0) / root_w, 4),
                "y": round((float(ab.get("y", 0)) - ry0) / root_h, 4),
                "w": round(float(ab.get("width", 0)) / root_w, 4),
                "h": round(float(ab.get("height", 0)) / root_h, 4),
                "role": role,
            })

        if role in ("IMAGE", "BUTTON"):
            return
        for c in n.get("children") or []:
            walk(c, depth + 1)

    walk(node, 0)
    clean_root, _ = parse_tags_and_name(str(node.get("name") or "FigCraftUI"))

    # Export 1:1 preview PNG and resolve/upload to rbxassetid:// for exact preview inside Studio
    preview_img = ""
    try:
        fpath, digest = export_node_png(fc, node["id"], [], clean_root)
        uri = cache.get(digest)
        if not uri and cloud.enabled:
            uri, aid = cloud.upload_image(fpath, f"Preview_{clean_root}")
            cache.put_many({digest: uri})
            if cfg.data.get("makeOpenUseOnUpload", True):
                cloud.grant_public_open_use([aid])
        if uri and uri.startswith("rbxassetid://"):
            preview_img = uri
    except Exception:
        preview_img = ""

    return {
        "ok": True,
        "targetId": str(node["id"]),
        "selectedName": clean_root.upper(),
        "width": root_w,
        "height": root_h,
        "previewImage": preview_img,
        "layers": rows[:40],
        "wireframe": wireframe[:60],
    }


def export_node_png(fc: FigCraftClient, node_id: Any, hide_ids: list[Any], name_hint: str) -> tuple[Path, str]:
    EXPORT_DIR.mkdir(parents=True, exist_ok=True)
    tmp_path = EXPORT_DIR / f"tmp_{str(node_id).replace(':', '_')}.png"
    did_hide = False
    if hide_ids:
        fc.call("batch", {
            "label": "Scraft Bake Isolation",
            "commands": [{"command": "node.set", "params": {"ids": hide_ids, "visible": False}}],
        })
        did_hide = True
    try:
        fc.call(
            "export",
            {
                "ids": [node_id],
                "format": "png",
                "scale": 2,
                "includeBoundingBox": True,
                "path": str(tmp_path),
            },
        )
    finally:
        if did_hide:
            fc.call("undo", {})

    raw_bytes = tmp_path.read_bytes()
    digest = hashlib.sha256(raw_bytes).hexdigest()
    final_path = EXPORT_DIR / f"{digest}.png"
    if not final_path.exists():
        tmp_path.replace(final_path)
    else:
        tmp_path.unlink(missing_ok=True)
    return final_path, digest


def build_ast(
    root_node: dict[str, Any],
    fc: FigCraftClient,
    cache: AssetCache,
    cloud: RobloxCloudClient,
    cfg: BridgeConfig,
    overrides: dict[str, str] | None = None,
    single_image: bool = False,
) -> dict[str, Any]:
    pending_uploads: dict[str, tuple[Path, str]] = {}

    def queue_export(node: dict[str, Any], hide_ids: list[Any]) -> str:
        clean_name, _ = parse_tags_and_name(str(node.get("name") or "Asset"))
        path, digest = export_node_png(fc, node["id"], hide_ids, clean_name)
        if not cache.get(digest) and digest not in pending_uploads:
            pending_uploads[digest] = (path, clean_name)
        return digest

    def map_node(
        node: dict[str, Any],
        force_single: bool = False,
        parent_abs: dict[str, Any] | None = None,
        parent_w: float | None = None,
        parent_h: float | None = None,
    ) -> dict[str, Any] | None:
        if node.get("visible") is False:
            return None
        clean_name, tags = parse_tags_and_name(str(node.get("name") or "Layer"))
        ntype = str(node.get("type", "FRAME")).upper()
        role = "IMAGE" if force_single else classify_node(node, overrides)[0]

        ab = node.get("absoluteBounds")
        rot = safe_float(node.get("rotation"), 0.0)
        w = max(1.0, safe_float(node.get("width"), 100.0))
        h = max(1.0, safe_float(node.get("height"), 100.0))
        if ab and parent_abs and abs(rot) < 0.01:
            x = safe_float(ab.get("x"), 0.0) - safe_float(parent_abs.get("x"), 0.0)
            y = safe_float(ab.get("y"), 0.0) - safe_float(parent_abs.get("y"), 0.0)
        else:
            x = safe_float(node.get("x"), 0.0)
            y = safe_float(node.get("y"), 0.0)

        node_opacity = max(0.0, min(1.0, safe_float(node.get("opacity"), 1.0)))

        out: dict[str, Any] = {
            "name": clean_name,
            "tags": tags,
            "role": role,
            "x": round(x, 2),
            "y": round(y, 2),
            "width": round(w, 2),
            "height": round(h, 2),
            "parentWidth": round(parent_w, 2) if parent_w else round(w, 2),
            "parentHeight": round(parent_h, 2) if parent_h else round(h, 2),
            "clip": bool(node.get("clip", False)),
            "rotation": rot,
            "opacity": node_opacity,
            "cornerRadius": safe_float(node.get("cornerRadius"), 0.0),
            "children": [],
        }

        if role == "IMAGE":
            digest = queue_export(node, [])
            out["className"] = "ImageLabel"
            out["imageDigest"] = digest
            out["backgroundTransparency"] = 1.0
            return out

        if role == "BAKE BG" or (role == "BUTTON" and any(is_fx_node(c) for c in (node.get("children") or []))):
            keep_children: list[dict[str, Any]] = []
            hide_ids: list[Any] = []
            for c in node.get("children") or []:
                if c.get("visible") is False:
                    continue
                if is_fx_node(c):
                    continue
                if role == "BUTTON":
                    if str(c.get("type", "")).upper() == "TEXT":
                        hide_ids.append(c["id"])
                        keep_children.append(c)
                    continue
                c_role, _ = classify_node(c, overrides)
                if c_role in ("BUTTON", "BAKE BG", "FRAME", "IMAGE") or str(c.get("type", "")).upper() == "TEXT":
                    hide_ids.append(c["id"])
                    keep_children.append(c)

            digest = queue_export(node, hide_ids)
            out["className"] = "ImageButton" if role == "BUTTON" else "ImageLabel"
            out["imageDigest"] = digest
            out["backgroundTransparency"] = 1.0
            for c in keep_children:
                mapped = map_node(c, False, ab, w, h)
                if mapped:
                    out["children"].append(mapped)
            return out

        if ntype == "TEXT":
            out["className"] = "TextLabel"
            txt = str(node.get("characters", ""))
            tcase = str(node.get("textCase") or "ORIGINAL").upper()
            if tcase == "UPPER":
                txt = txt.upper()
            elif tcase == "LOWER":
                txt = txt.lower()
            elif tcase == "TITLE":
                txt = txt.title()
            out["text"] = txt
            out["fontSize"] = round(safe_float(node.get("fontSize"), 14.0))
            out["fontFamily"] = str(node.get("fontFamily") or "Montserrat")
            out["fontWeight"] = int(safe_float(node.get("fontWeight"), 700.0))
            out["textAlign"] = str(node.get("textAlign") or "LEFT").upper()
            out["textAlignVertical"] = str(node.get("textAlignVertical") or "TOP").upper()
            auto_resize = str(node.get("textAutoResize") or "NONE").upper()
            out["textWrapped"] = (auto_resize != "WIDTH_AND_HEIGHT") or ("\n" in txt)
            tc, tt = parse_solid_fill(node.get("fills"))
            out["textColor"] = tc or "#FFFFFF"
            out["textTransparency"] = round(1.0 - (1.0 - tt) * node_opacity, 3)
            out["backgroundTransparency"] = 1.0
            tstrokes = node.get("strokes") or []
            if tstrokes and isinstance(tstrokes[0], dict) and tstrokes[0].get("visible", True):
                out["textStroke"] = {
                    "color": str(tstrokes[0].get("color", "#000000"))[:7],
                    "thickness": safe_float(node.get("strokeWeight"), 1.2),
                }
            return out

        out["className"] = "TextButton" if role == "BUTTON" else "Frame"
        if role == "BUTTON":
            out["text"] = ""
        bg_col, bg_tr = parse_solid_fill(node.get("fills"))
        out["backgroundColor"] = bg_col or "#151821"
        out["backgroundTransparency"] = round(1.0 - (1.0 - bg_tr) * node_opacity, 3)
        grad = parse_gradient(node.get("fills"))
        if grad:
            out["gradient"] = grad

        strokes = node.get("strokes") or []
        if strokes and isinstance(strokes[0], dict) and strokes[0].get("visible", True):
            out["stroke"] = {
                "color": str(strokes[0].get("color", "#000000"))[:7],
                "thickness": safe_float(node.get("strokeWeight"), 1.0),
            }

        for c in node.get("children") or []:
            mapped = map_node(c, False, ab, w, h)
            if mapped:
                out["children"].append(mapped)
        return out

    root_ast = map_node(root_node, force_single=single_image)
    stats = {"uploaded": 0, "cacheHits": 0, "localOnly": 0, "openUseGranted": 0}
    new_cache: dict[str, str] = {}
    new_asset_ids: list[int] = []

    if pending_uploads and cloud.enabled:
        with ThreadPoolExecutor(max_workers=4) as pool:
            futs = {
                pool.submit(cloud.upload_image, fpath, dname): digest
                for digest, (fpath, dname) in pending_uploads.items()
            }
            for fut in as_completed(futs):
                digest = futs[fut]
                uri, aid = fut.result()
                new_cache[digest] = uri
                cache.put_many({digest: uri})
                new_asset_ids.append(aid)
                stats["uploaded"] += 1

        if cfg.data.get("makeOpenUseOnUpload", True) and new_asset_ids:
            grant_res = cloud.grant_public_open_use(new_asset_ids)
            stats["openUseGranted"] = len(grant_res.get("successAssetIds") or new_asset_ids)

    def resolve_digests(node: dict[str, Any]) -> None:
        digest = node.pop("imageDigest", None)
        if digest:
            uri = cache.get(digest)
            if uri:
                if digest not in new_cache:
                    stats["cacheHits"] += 1
                node["image"] = uri
            else:
                stats["localOnly"] += 1
                node["image"] = f"http://127.0.0.1:{BRIDGE_PORT}/assets/{digest}.png"
        for c in node.get("children") or []:
            resolve_digests(c)

    if root_ast:
        resolve_digests(root_ast)

    return {
        "ok": True,
        "root": root_ast,
        "stats": stats,
        "uploadedAssetIds": new_asset_ids,
        "openCloudEnabled": cloud.enabled,
        "requiresOpenCloud": (not cloud.enabled and stats["localOnly"] > 0),
    }


def load_skin_assets() -> dict[str, str]:
    if SKIN_MAP_FILE.exists():
        try:
            return json.loads(SKIN_MAP_FILE.read_text(encoding="utf-8"))
        except Exception:
            pass
    return {}


CONFIG = BridgeConfig()
CACHE = AssetCache()


class ScraftHandler(BaseHTTPRequestHandler):
    def _read_json(self) -> dict[str, Any]:
        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0:
            return {}
        return json.loads(self.rfile.read(length).decode("utf-8"))

    def _send_json(self, code: int, payload: dict[str, Any]) -> None:
        raw = json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self) -> None:
        if self.path == "/health":
            self._send_json(200, {"ok": True, "service": "scraft-bridge", "version": "2.0"})
            return
        if self.path == "/config":
            self._send_json(200, {"ok": True, "config": CONFIG.public_view()})
            return
        if self.path == "/skin":
            self._send_json(200, {"ok": True, "assets": load_skin_assets()})
            return
        if self.path.startswith("/assets/"):
            fpath = EXPORT_DIR / Path(self.path).name
            if fpath.is_file():
                data = fpath.read_bytes()
                self.send_response(200)
                self.send_header("Content-Type", "image/png")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
        self._send_json(404, {"ok": False, "error": "Not found"})

    def do_POST(self) -> None:
        try:
            body = self._read_json()
            if self.path == "/config":
                self._send_json(200, {"ok": True, "config": CONFIG.update(body)})
                return

            if self.path == "/skin/upload":
                cloud = RobloxCloudClient(CONFIG.data)
                if not cloud.enabled:
                    raise RuntimeError("Isi Open Cloud API Key & Creator ID dulu untuk upload skin.")
                skin = load_skin_assets()
                files = [p for p in SKIN_DIR.glob("*.png") if p.stem not in skin and p.name not in skin]
                uploaded_ids: list[int] = []
                with ThreadPoolExecutor(max_workers=5) as pool:
                    futs = {pool.submit(cloud.upload_image, p, f"ScraftSkin_{p.stem}"): p for p in files}
                    for fut in as_completed(futs):
                        p = futs[fut]
                        uri, aid = fut.result()
                        skin[p.stem] = uri
                        uploaded_ids.append(aid)
                if uploaded_ids and CONFIG.data.get("makeOpenUseOnUpload", True):
                    cloud.grant_public_open_use(uploaded_ids)
                SKIN_MAP_FILE.write_text(json.dumps(skin, indent=2), encoding="utf-8")
                self._send_json(200, {"ok": True, "assets": skin, "uploaded": len(uploaded_ids)})
                return

            if self.path == "/open-use":
                cloud = RobloxCloudClient(CONFIG.data)
                if not cloud.api_key:
                    raise RuntimeError("Open Cloud API Key belum diisi.")
                res = cloud.grant_public_open_use(body.get("assetIds") or [])
                self._send_json(200, {"ok": True, "result": res})
                return

            fc = FigCraftClient(FIGCRAFT_PORT)
            try:
                tree = get_target_tree(fc, body.get("targetId"))
                overrides = body.get("roleOverrides") or {}
                cloud = RobloxCloudClient(CONFIG.data)
                if self.path == "/fetch":
                    self._send_json(200, collect_preview(tree, fc, CACHE, cloud, CONFIG, overrides))
                    return
                if self.path == "/build":
                    self._send_json(200, build_ast(tree, fc, CACHE, cloud, CONFIG, overrides, single_image=False))
                    return
                if self.path == "/build-single":
                    self._send_json(200, build_ast(tree, fc, CACHE, cloud, CONFIG, overrides, single_image=True))
                    return
            finally:
                fc.close()

            self._send_json(404, {"ok": False, "error": f"Unknown endpoint {self.path}"})
        except Exception as exc:
            self._send_json(500, {"ok": False, "error": str(exc)})


if __name__ == "__main__":
    EXPORT_DIR.mkdir(parents=True, exist_ok=True)
    server = ThreadingHTTPServer(("127.0.0.1", BRIDGE_PORT), ScraftHandler)
    print(f"[SCRAFT Bridge] Listening on http://127.0.0.1:{BRIDGE_PORT}")
    server.serve_forever()
