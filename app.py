import json, subprocess
from flask import Flask, request, render_template, Response

app = Flask(__name__)
SWI = ["swipl", "-q", "-s", "prolog/kb.pl", "-t", "halt"]


def prolog(goal, payload=""):
    p = subprocess.run(SWI + ["-g", goal], input=payload, capture_output=True,
                       text=True, timeout=90)
    if p.returncode != 0:
        raise RuntimeError(p.stderr[-800:] or "Prolog error")
    return p.stdout


@app.route("/")
def index():
    return render_template("index.html")


@app.route("/api/kb")
def kb():
    return Response(prolog("dump"), mimetype="application/json")


@app.route("/api/diagnose", methods=["POST"])
def diagnose():
    cases = (request.get_json(force=True) or {}).get("cases", [])[:2000]
    try:
        out = prolog("run", json.dumps({"cases": cases}))
    except Exception as e:
        return Response(json.dumps({"error": str(e)}), 500, mimetype="application/json")
    return Response(out, mimetype="application/json")
