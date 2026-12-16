"""Self-check: fake OpenRouter + fake local, real shim. Run: python3 test_shim.py"""
import json, os, urllib.error, subprocess, sys, threading, time, urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer

def mdl(i, ctx=200000, tools=True, exp=None, out="text", price="0", created=0, inp=("text",)):
    return {"id": i, "created": created, "pricing": {"prompt": price, "completion": price}, "context_length": ctx, "expiration_date": exp, "supported_parameters": ["tools"] if tools else [],
            "architecture": {"input_modalities": list(inp), "output_modalities": [out]}}
MODELS_PAYLOAD = {"data": [mdl("a/small:free", 130000), mdl("b/big:free", 1000000), mdl("c/notools:free", tools=False),
                           mdl("d/short:free", 32000), mdl("e/gone:free", exp="2000-01-01"), mdl("f/pin:free", 150000),
                           mdl("g/embed-x:free"), mdl("h/img:free", out="image"), mdl("i/paid", 1000000), mdl("v/vis:free", 300000, inp=("text", "image")), mdl("m/omni:free", 300000, inp=("text", "image", "audio", "file")), mdl("b/big", price="0.000005"), mdl("a/small", price="0.000001"), mdl("j/mid", price="0.000001"), mdl("openrouter/free", 2000000)]}
LOCAL_STATE = {"loaded": True, "busy": False}  # what the fake llama-swap reports

def fake(tag, fail):
    class F(BaseHTTPRequestHandler):
        def log_message(self, *a): pass
        def do_GET(self):  # llama-swap /running + /upstream/qwen4-35b/slots; OpenRouter /v1/models
            if self.path == "/v1/models":
                self.send_response(200); self.end_headers(); self.wfile.write(json.dumps(MODELS_PAYLOAD).encode()); return
            if self.path == "/running":
                b = {"running": [{"model": "qwen4-35b", "state": "ready"}] if LOCAL_STATE["loaded"] else []}
            else:
                assert LOCAL_STATE["loaded"], "slots asked while not loaded"
                b = [{"id": 0, "is_processing": LOCAL_STATE["busy"]}]
            self.send_response(200); self.end_headers(); self.wfile.write(json.dumps(b).encode())
        def do_POST(self):
            req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            if fail(req):
                self.send_response(429); self.send_header("Retry-After", "1"); self.end_headers(); self.wfile.write(b"{}"); return
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream" if req.get("stream") else "application/json")
            self.end_headers()
            out = [b"data: " + tag.encode() + b"\n\n", b"data: [DONE]\n\n"] if req.get("stream") else [json.dumps({"tag": tag, "model": req["model"]}).encode()]
            for o in out: self.wfile.write(o); self.wfile.flush()
    s = HTTPServer(("127.0.0.1", 0), F); threading.Thread(target=s.serve_forever, daemon=True).start()
    return s.server_port

orp = fake("or", lambda r: r["model"] == "bad:free")
loc = fake("local", lambda r: False)
env = {**os.environ, "ORFREE_PORT": "18795", "OPENROUTER_API_KEY": "k", "ORFREE_MODELS": "good:free",
       "ORFREE_UPSTREAM": f"http://127.0.0.1:{orp}", "ORFREE_LOCAL_URL": f"http://127.0.0.1:{loc}"}
def run(models, **kw):
    p = subprocess.Popen([sys.executable, os.path.join(os.path.dirname(__file__), "shim.py")], env={**env, "ORFREE_MODELS": models, **kw}); time.sleep(1); return p
def call(stream, model="auto", **extra):
    r = urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:18795/v1/chat/completions", json.dumps({"model": model, "stream": stream, **extra}).encode(), {"Content-Type": "application/json"}))
    LAST["reason"] = r.headers["X-Route-Reason"]
    return r.headers["X-Route"], r.read()
LAST = {}
p = run("good:free")
try:
    assert call(False)[0] == "openrouter" and b'"good:free"' in call(False)[1]
    r, b = call(True); assert r == "openrouter" and b"[DONE]" in b
    # overflow: idle local -> local; busy or not loaded -> OpenRouter
    assert LAST["reason"] == "auto good:free:ok", LAST
    for loaded, busy, want, why in ((True, False, "local", "overflow qwen4-35b-idle local"),
                                    (True, True, "openrouter", "overflow qwen4-35b-busy good:free:ok"),
                                    (False, False, "openrouter", "overflow qwen4-35b-not-loaded good:free:ok")):
        LOCAL_STATE.update(loaded=loaded, busy=busy)
        assert call(False, "orfree/overflow")[0] == want, (loaded, busy, want)
        assert LAST["reason"] == why, LAST
    LOCAL_STATE.update(loaded=True, busy=False)
    # hybrid: OpenRouter first even when local is idle; secrets stay local
    assert call(False, "orfree/hybrid")[0] == "openrouter" and LAST["reason"] == "hybrid good:free:ok", LAST
    r, b = call(False, "orfree/hybrid", messages=[{"role": "user", "content": "ghp_" + "B" * 36}])
    assert r == "local" and LAST["reason"] == "hybrid secret-in-body local", LAST
    # credentials never go to OpenRouter, in any mode
    for secret in ("sk-or-v1-" + "a" * 64, "ghp_" + "B" * 36, 'api_key: "abcdefghijklmnop1234"'):
        r, b = call(False, messages=[{"role": "user", "content": "x " + secret}])
        assert r == "local" and LAST["reason"] == "auto secret-in-body local", (secret, LAST)
    assert call(False, messages=[{"role": "user", "content": "max_tokens: 6144, api_key: llamacpp"}])[0] == "openrouter"
finally: p.kill(); p.wait()
p = run("bad:free,bad:free")
try:
    r, b = call(False); assert r == "local" and b'"chat"' in b, (r, b)
    assert LAST["reason"] == "auto bad:free:429 bad:free:cooldown local", LAST
    r, b = call(True); assert r == "local" and b"[DONE]" in b   # second call hits cooldown path
    assert LAST["reason"] == "auto bad:free:cooldown bad:free:cooldown local", LAST
    r, b = call(False, "orfree/hybrid"); assert r == "local" and b'"chat"' in b, (r, b)
    assert LAST["reason"] == "hybrid bad:free:cooldown bad:free:cooldown local", LAST
finally: p.kill(); p.wait()
# dynamic chain: filters, pin first, then ctx desc, floor last, local after
p = run("f/pin:free,z/removed:free", ORFREE_AUTO="1")
try:
    assert call(False)[0] == "openrouter" and b'"f/pin:free"' in call(False)[1]
    assert LAST["reason"] == "auto pin:free:ok", LAST
finally: p.kill(); p.wait()
MODELS_PAYLOAD["data"] += [mdl("j/mid:free", 500000, created=9), mdl("k/new:free", created=99)]
MODELS_PAYLOAD["data"][0]["created"] = 5
import importlib.util
spec = importlib.util.spec_from_file_location("shim", os.path.join(os.path.dirname(__file__), "shim.py")); sh = importlib.util.module_from_spec(spec); spec.loader.exec_module(sh)
assert sh.pick_free(MODELS_PAYLOAD, pins=["f/pin:free", "z/removed:free"]) == ["f/pin:free", "b/big:free", "j/mid:free", "a/small:free"]
# paid price desc (b>j=a), created newest first on ties (j=9 before a=5), no-sibling k/new last
sh.MAX_CHAIN = 10
assert sh.pick_free(MODELS_PAYLOAD, pins=["f/pin:free"]) == ["f/pin:free", "b/big:free", "j/mid:free", "a/small:free", "k/new:free", "m/omni:free", "v/vis:free"], sh.pick_free(MODELS_PAYLOAD, pins=["f/pin:free"])
# modality filter: same ranking, only models listing every needed input
assert sh.pick_free(MODELS_PAYLOAD, need=frozenset({"image"})) == ["m/omni:free", "v/vis:free"]
assert sh.pick_free(MODELS_PAYLOAD, need=frozenset({"image", "audio"})) == ["m/omni:free"]
assert sh.pick_free(MODELS_PAYLOAD, need=frozenset({"video"})) == []
assert sh.needed_modalities({"messages": [{"role": "user", "content": [{"type": "text", "text": "x"}, {"type": "image_url", "image_url": {}}, {"type": "input_audio"}, {"type": "file"}]}]}) == {"image", "audio", "file"}
assert sh.needed_modalities({"messages": [{"role": "user", "content": "plain"}]}) == frozenset()
assert sh.pick_free({"data": []}) == []
# modality-aware routing end to end
IMG = [{"role": "user", "content": [{"type": "image_url", "image_url": {"url": "data:image/png;base64,AA"}}]}]
AUD = [{"role": "user", "content": [{"type": "input_audio", "input_audio": {"data": "AA", "format": "wav"}}]}]
p = run("f/pin:free", ORFREE_AUTO="1")
try:
    r, b = call(False, messages=IMG); assert r == "openrouter" and b'"m/omni:free"' in b, b   # pin f/pin lacks image
    assert LAST["reason"] == "auto need-image omni:free:ok", LAST
    r, b = call(False, messages=AUD); assert b'"m/omni:free"' in b, b
    assert call(False, "orfree/overflow", messages=IMG)[0] == "openrouter"   # local idle, but chat cannot see images
    r, b = call(False, "orfree/hybrid", messages=IMG + [{"role": "user", "content": "ghp_" + "B" * 36}])
    assert r == "local" and b'"vision"' in b and LAST["reason"] == "hybrid need-image secret-in-body local", (b, LAST)
finally: p.kill(); p.wait()
p = run("f/pin:free", ORFREE_AUTO="1", ORFREE_UPSTREAM="http://127.0.0.1:1")
try:
    r, b = call(False, messages=IMG); assert r == "local" and b'"vision"' in b, (r, b)   # OpenRouter down: local vision alias
    try: call(False, messages=AUD); assert False, "audio must not reach text-only local"
    except urllib.error.HTTPError as e: assert e.code == 502 and b"no free OpenRouter model" in e.read()
finally: p.kill(); p.wait()
# every :free fails -> floor tried, then local; refresh failure keeps chain (static list before first success)
p = run("good:free", ORFREE_AUTO="1", ORFREE_UPSTREAM="http://127.0.0.1:1")
try:
    r, b = call(False); assert r == "local", r
    assert LAST["reason"] == "auto good:free:conn-error free:conn-error local", LAST
finally: p.kill(); p.wait()
print("ok")
