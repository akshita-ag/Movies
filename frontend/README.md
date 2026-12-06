# Cinelog (Flask front end)

## Run (mock mode, no database needed)
```
python -m venv venv && source venv/bin/activate     # Windows: venv\Scripts\activate
pip install -r requirements.txt
python run.py                                       # http://127.0.0.1:5000
```
Mock logins: `demo / demo123` (user), `admin / admin123` (admin).

## Run against MySQL
1. Load the team's dump (schema + procedures + data) into MySQL 8.
2. Run `../sql/procedures.sql` in MySQL Workbench (adds `account.role`, the unique movie title, the profile triggers and every `sp_*`). Read its header: it assumes column names, and you must set a werkzeug hash on the seed accounts and mark one account `role='admin'`.
3. Set env vars, then start the app:
```
export USE_MOCK=0 DB_HOST=localhost DB_USER=root DB_PASSWORD=... DB_NAME=movie_db SECRET_KEY=something-random
python run.py
```
(Windows PowerShell: `$env:USE_MOCK="0"` etc.)

## Layout
- `app/db.py` the only place that talks to MySQL (`call_proc`) plus DB error -> friendly message mapping
- `app/services.py` one function per stored procedure
- `app/routes/` auth, user, admin blueprints; `app/templates/`, `app/static/css/`
- `app/mock_db.py` in-memory stand-in for every procedure in PROCEDURES.md
- `app/validators.py` input checks before anything reaches the DB

## Switching mock -> real
Nothing in routes/templates changes. If a real procedure returns different column names, fix the
template or the service wrapper, or ask the schema owner to match PROCEDURES.md.
