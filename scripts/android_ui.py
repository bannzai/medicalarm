"""接続中の Android のエミュレータを、画面に出ている文字を頼りに操作する。

使い方: android_ui.py <スクリーンショットの出力先> <手順>...
手順: tap:<正規表現> (出るまで待って押す) | see:<正規表現> (出るまで待つ) | text:<ASCII の文字列> | shot:<画像の名前> | back
終了コード: 0 = 全部の手順が済んだ / 1 = 文字が時間内に出なかったか、操作を端末に送れなかった
"""

import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET


def shell(command):
    """端末の shell で command を実行し、標準出力を返す。"""
    return subprocess.run(["adb", "shell", command], capture_output=True, text=True, timeout=60).stdout


def send_input(arguments):
    """端末の input コマンドで操作を送る。送れなければ例外で止まる。"""
    subprocess.run(["adb", "shell", f"input {arguments}"], check=True, timeout=60)


def screenshot(name):
    """今の画面を <出力先>/<name>.png に書き出す。"""
    with open(f"{sys.argv[1]}/{name}.png", "wb") as file:
        subprocess.run(["adb", "exec-out", "screencap", "-p"], stdout=file, check=True)


def tap(bounds):
    """bounds ([左, 上, 右, 下]) の中央を押す。"""
    send_input(f"tap {(bounds[0] + bounds[2]) // 2} {(bounds[1] + bounds[3]) // 2}")


def elements():
    """画面の要素の (文字, 座標) を返す。画面が動いていて取得に失敗した時は空。文字の無い入力欄の文字は EDIT にする。"""
    # 取得に失敗した回に前の画面を読まないよう、先に消す
    shell("rm -f /sdcard/ui.xml; uiautomator dump /sdcard/ui.xml")
    try:
        root = ET.fromstring(shell("cat /sdcard/ui.xml"))
    except ET.ParseError:
        return []
    found = []
    for node in root.iter("node"):
        label = "|".join(value for value in (node.get("text"), node.get("content-desc"), node.get("hint")) if value)
        if label or node.get("class", "").endswith("EditText"):
            found.append((label or "EDIT", [int(value) for value in re.findall(r"\d+", node.get("bounds"))]))
    return found


def find(pattern):
    """pattern に合う要素の座標を返す。途中で通知の許可のダイアログが出たら許可する。"""
    # CI のエミュレータは画面の取得に 1 回数秒かかるため、数回は取り直せる長さにする
    deadline = time.monotonic() + 40
    while True:
        current = elements()
        for label, bounds in current:
            if re.search("^許可(する)?$", label):
                screenshot("permission")
                tap(bounds)
            if re.search(pattern, label, re.S):
                return bounds
        if time.monotonic() > deadline:
            screenshot("not-found")
            print(f"画面に出ませんでした: {pattern} / 出ている文字: {[label for label, _ in current]}", file=sys.stderr)
            sys.exit(1)


for step in sys.argv[2:]:
    kind, _, value = step.partition(":")
    print(step, flush=True)
    if kind == "tap":
        tap(find(value))
        # 押した後の画面の切り替わりを待つ (実測で足りた値)
        time.sleep(1.2)
    elif kind == "see":
        find(value)
    elif kind == "text":
        send_input(f"text {value}")
    elif kind == "shot":
        screenshot(value)
    elif kind == "back":
        send_input("keyevent 4")
        # 前の画面に戻る動きを待つ (実測で足りた値)
        time.sleep(1)
    else:
        sys.exit(f"知らない手順です: {step}")
