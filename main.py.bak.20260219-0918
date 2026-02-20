from fastapi import FastAPI, UploadFile, File, Form, HTTPException
from fastapi.responses import HTMLResponse, JSONResponse
import csv
import io
import os
import re
import psycopg2

# ---------------------------------------------------------
# DB接続（K8s Secret の DATABASE_URL を使用）
# 例: postgresql+psycopg2://appuser:apppass@172.20.128.236:5432/appdb
# psycopg2 は "postgresql+psycopg2://" ではなく "postgresql://" で接続できるので正規化
# ---------------------------------------------------------
RAW_URL = os.environ.get("DATABASE_URL", "")
DATABASE_URL = RAW_URL.replace("postgresql+psycopg2://", "postgresql://")

def get_conn():
    return psycopg2.connect(DATABASE_URL)

app = FastAPI(title="Phonebook - 内線検索")

# ---------------------------------------------------------
# ヘルス
# ---------------------------------------------------------
@app.get("/healthz")
def healthz():
    return {"status": "ok"}

# ---------------------------------------------------------
# 部署一覧 API（UIプルダウン用）
# ---------------------------------------------------------
@app.get("/departments")
def list_departments():
    try:
        conn = get_conn()
        cur = conn.cursor()
        cur.execute("""
            SELECT DISTINCT department
            FROM phonebook.extensions
            WHERE department IS NOT NULL AND department <> ''
            ORDER BY department ASC
        """)
        rows = [r[0] for r in cur.fetchall()]
        conn.close()
        return rows
    except Exception as e:
        return JSONResponse(status_code=500, content={"error": str(e)})

# ---------------------------------------------------------
# 内線検索 API
# GET /extensions?q=検索語&department=部署名（任意）
# ---------------------------------------------------------
@app.get("/extensions")
def search_extensions(q: str = "", department: str = ""):
    try:
        conn = get_conn()
        cur = conn.cursor()

        params = []
        where = []
        if q:
            where.append("(name ILIKE %s OR department ILIKE %s)")
            like = f"%{q}%"
            params.extend([like, like])
        if department:
            where.append("department = %s")
            params.append(department)

        where_sql = f"WHERE {' AND '.join(where)}" if where else ""
        sql = f"""
            SELECT ext, name, department
            FROM phonebook.extensions
            {where_sql}
            ORDER BY ext ASC
            LIMIT 50
        """
        cur.execute(sql, params)
        rows = cur.fetchall()
        conn.close()

        return [{"ext": r[0], "name": r[1], "department": r[2]} for r in rows]
    except Exception as e:
        return JSONResponse(status_code=500, content={"error": str(e)})

# ---------------------------------------------------------
# CSVインポート（ext,name,department）
# POST /import/csv  multipart/form-data:
#   - file: CSV(UTF-8/BOM可)
#   - replace_all: true で全入替
#
# 改良点：
#  - ext: 全角→半角、非数字除去（"0551228780fax" -> "0551228780"）
#  - department: 全角スペース→半角、前後trim、連続空白圧縮
#  - 失敗時にCSVの行番号を返す
# ---------------------------------------------------------
@app.post("/import/csv")
def import_csv(file: UploadFile = File(...), replace_all: bool = Form(True)):
    try:
        content = file.file.read().decode("utf-8-sig")  # UTF-8/BOM対応
    except UnicodeDecodeError:
        raise HTTPException(status_code=400, detail="CSVの文字コードはUTF-8で保存してください（Excel: CSV UTF-8）。")

    reader = csv.DictReader(io.StringIO(content))

    # 必須列チェック（厳密）
    required = {"ext", "name", "department"}
    got = { (c or "").strip().lower() for c in (reader.fieldnames or []) }
    if got != required:
        raise HTTPException(status_code=400, detail="CSVヘッダは 'ext,name,department' を指定してください")

    rows = list(reader)

    conn = None
    try:
        conn = get_conn()
        cur = conn.cursor()
        if replace_all:
            cur.execute("DELETE FROM phonebook.extensions;")

        for idx, r in enumerate(rows, start=2):  # データはCSVの2行目から
            # --- ext を正規化（数字のみ） ---
            raw_ext = (r["ext"] or "").strip()
            raw_ext = raw_ext.translate(str.maketrans("０１２３４５６７８９", "0123456789"))
            raw_ext = re.sub(r"[^0-9]", "", raw_ext)
            if not raw_ext:
                raise HTTPException(status_code=400, detail=f"{idx}行目: ext に数値がありません")
            try:
                ext = raw_ext
            except Exception:
                raise HTTPException(status_code=400, detail=f"{idx}行目: ext を数値に変換できません（値: {r['ext']}）")

            # --- name ---
            name = (r["name"] or "").strip()

            # --- department を正規化 ---
            dept = (r["department"] or "")
            dept = dept.replace("\u3000", " ")  # 全角スペース→半角
            dept = dept.strip()
            dept = re.sub(r"\s+", " ", dept)    # 連続空白を1つに

            cur.execute("""
                INSERT INTO phonebook.extensions (ext, name, department)
                VALUES (%s, %s, %s)
                ON CONFLICT (ext) DO UPDATE
                  SET name = EXCLUDED.name,
                      department = EXCLUDED.department
            """, (ext, name, dept))

        conn.commit()
        return {"imported": len(rows), "replaced_all": replace_all}

    except HTTPException:
        if conn: conn.rollback()
        raise
    except Exception as e:
        if conn: conn.rollback()
        return JSONResponse(status_code=500, content={"error": str(e)})
    finally:
        if conn:
            conn.close()

# ---------------------------------------------------------
# トップ画面（検索フォーム + 表形式の結果 + 部署プルダウン）
# GET /?q=...&department=...
# ---------------------------------------------------------
@app.get("/", response_class=HTMLResponse)
def index(q: str = "", department: str = ""):
    # 部署一覧
    departments = []
    try:
        conn = get_conn()
        cur = conn.cursor()
        cur.execute("""
            SELECT DISTINCT department
            FROM phonebook.extensions
            WHERE department IS NOT NULL AND department <> ''
            ORDER BY department ASC
        """)
        departments = [r[0] for r in cur.fetchall()]
        conn.close()
    except Exception:
        departments = []

    # 検索結果
    rows = []
    error = ""
    try:
        conn = get_conn()
        cur = conn.cursor()

        params = []
        where = []
        if q:
            where.append("(name ILIKE %s OR department ILIKE %s)")
            like = f"%{q}%"
            params.extend([like, like])
        if department:
            where.append("department = %s")
            params.append(department)

        where_sql = f"WHERE {' AND '.join(where)}" if where else ""
        sql = f"""
            SELECT ext, name, department
            FROM phonebook.extensions
            {where_sql}
            ORDER BY ext ASC
            LIMIT 50
        """
        cur.execute(sql, params)
        rows = cur.fetchall()
        conn.close()
    except Exception as e:
        error = str(e)
    
    # HTML描画（正しい <form> を使用）
    html = f"""<!doctype html>
<html lang="ja">
<head>
<meta charset="utf-8">
<title>内線番号検索</title>
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>
 body{{font-family:system-ui, sans-serif; margin:24px}}
 input,select,button{{font-size:16px; padding:6px 8px; margin-right:8px}}
 table{{border-collapse:collapse; margin-top:16px; width:100%}}
 th,td{{border:1px solid #ddd; padding:8px}}
 th{{background:#f5f5f5}}
 tr:nth-child(even){{background:#fafafa}}
 .err{{color:#b00020; margin-top:12px}}
 .note{{color:#666; font-size:14px}}
</style>
</head>
<body>
  <h1>内線番号検索</h1>

  <form action="/" method="get" accept-charset="UTF-8">
    <input type="text" name="q" value="{q}" placeholder="名前 / 部署 を検索">
    <select name="department">
      <option value="">（部署を選択）</option>
      {''.join([
        f'<option value="{d}" ' + ('selected' if d==department else '') + f'>{d}</option>'
        for d in departments
      ])}
    </select>
    <button type="submit">検索</button>
  </form>

  <div class="note">最大50件まで表示。部分一致検索は日本語でも高速（pg_trgm + GIN）。</div>
  {f'<div class="err">{error}</div>' if error else ''}

  {'' if not rows else
    '<table><thead><tr><th>内線/ FAX</th><th>氏名/ 名称</th><th>部署</th></tr></thead><tbody>' +
    ''.join(f'<tr><td>{ext}</td><td>{name}</td><td>{dept}</td></tr>' for ext,name,dept in rows) +
    '</tbody></table>'
  }

  <hr>
  <p class="note">API: <code>/extensions?q=...</code>, <code>/departments</code>, <code>/import/csv</code>, <code>/healthz</code></p>
</body>
</html>
"""
    return HTMLResponse(content=html)
