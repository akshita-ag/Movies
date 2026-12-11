# CineLog: Setup and Run Guide

CineLog is a movie tracking and recommendation application. Users create profiles, browse movies, rate them, record what they watch, set favourite genres and tags, and get recommendations. Admins manage movies, people, tags, plans and accounts, and view reports.

- **Database:** MySQL 8 (schema, stored procedures, triggers, events)
- **Application:** Python 3 + Flask web app
- **Data loader (ETL):** Python script using MovieLens, TMDB (via Kaggle) and Faker

## 1. Required software

| Software | Version | Download page |
|---|---|---|
| Python | 3.10 or newer | https://www.python.org/downloads/ |
| MySQL Community Server | **8.0.13 or newer** (8.4 LTS works) | https://dev.mysql.com/downloads/mysql/ |
| MySQL Workbench (to run the SQL files and inspect data) | 8.0 or newer | https://dev.mysql.com/downloads/workbench/ |
| A web browser | Any current version | n/a |

MySQL 8.0.13+ is required because the schema uses an expression default (`DEFAULT (CURRENT_USER())`), CHECK constraints, and window functions (`ROW_NUMBER() OVER`).

Internet access is needed once, to install Python packages and (for the ETL only) to download the two Kaggle datasets.

## 2. Python libraries

| Library | Used by | PyPI page |
|---|---|---|
| Flask (>= 3.0, also installs Werkzeug) | web app | https://pypi.org/project/Flask/ |
| mysql-connector-python (>= 8.4) | web app and ETL | https://pypi.org/project/mysql-connector-python/ |
| pandas | ETL only | https://pypi.org/project/pandas/ |
| kagglehub | ETL only | https://pypi.org/project/kagglehub/ |
| Faker | ETL only | https://pypi.org/project/Faker/ |

Datasets downloaded by the ETL:

- MovieLens Latest Small: https://www.kaggle.com/datasets/grouplens/movielens-latest-small
- TMDB 5000 Movie Dataset (credits file): https://www.kaggle.com/datasets/tmdb/tmdb-movie-metadata

## 3. Expected directory layout

Unzip or clone the project to any folder you can write to. This guide calls it `cinelog/` (for example `~/cinelog` on macOS/Linux, `C:\cinelog` on Windows).

```
cinelog/
├── sql/
│   ├── create.sql          # database + 14 tables
│   ├── procedures.sql      # all sp_* stored procedures
│   ├── triggers.sql        # triggers + rating_history, audit_log tables
│   └── events.sql          # scheduled events + snapshot/report tables
├── etl/
│   └── ETL.py              # loads MovieLens/TMDB/Faker data
└── webapp/
    ├── run.py              # starts the web app
    ├── config.py           # database settings (read from environment variables)
    ├── requirements.txt
    └── app/
        ├── __init__.py
        ├── db.py           # the only module that talks to MySQL
        ├── services.py     # one function per stored procedure
        ├── validators.py
        ├── mock_db.py      # in-memory stand-in (only used when USE_MOCK=1)
        ├── routes/         # auth.py, user.py, admin.py
        ├── templates/
        └── static/css/
```

`run.py` and `config.py` must sit next to the `app/` folder, because the app imports them from there.

## 4. Install the Python packages

From the `cinelog/` folder:

```bash
python -m venv venv

# activate the virtual environment
source venv/bin/activate          # macOS / Linux
venv\Scripts\activate             # Windows (Command Prompt or PowerShell)

pip install -r webapp/requirements.txt
pip install pandas kagglehub Faker      # only needed to run the ETL
```

## 5. Create the database

Run the SQL files **in this order**. Use MySQL Workbench (File, Open SQL Script, then run it) or the command line. The MySQL user needs privileges to create databases, procedures, triggers and events.

```bash
mysql -u root -p < sql/create.sql
mysql -u root -p < sql/procedures.sql
mysql -u root -p movie_db < sql/triggers.sql
mysql -u root -p movie_db < sql/events.sql
```

Notes:

- `create.sql` creates the `movie_db` database. `procedures.sql` starts with `USE movie_db;`. `triggers.sql` and `events.sql` have no `USE` line, so pass `movie_db` on the command line as shown (or add `USE movie_db;` at the top when running them in Workbench).
- Events only run while the scheduler is on. Check it and enable it if needed (requires a privileged user):

```sql
SHOW VARIABLES LIKE 'event_scheduler';
SET GLOBAL event_scheduler = ON;
```

To keep it on after a server restart, add `event_scheduler=ON` under `[mysqld]` in `my.cnf` / `my.ini`.

## 6. Load the data

With the database created, run the ETL from the `cinelog/` folder:

```bash
python etl/ETL.py
```

It asks for your MySQL username and password, connects to `localhost`, database `movie_db`, then downloads the two Kaggle datasets and loads:

- about 1000 movies with genres, tags, and cast/crew links
- the people (actors, directors, producers) for those movies
- 210 generated accounts with about 500 profiles, plus favourites, ratings and watch history

It prints the row count of every table when it finishes. Faker generates the account passwords, so you will not know them. Create your own login accounts as described in the next step.

**Important:** the ETL runs `DELETE FROM account` before loading, so always run it **before** creating your own accounts, and do not re-run it afterwards unless you are happy to lose them.

### Alternative: import the submitted dump

If you were given a single dump file instead, skip sections 5 and 6 and run:

```bash
mysql -u root -p < cinelog_dump.sql
```

The dump contains the tables, data, procedures, triggers and events. It was created with:

```bash
mysqldump -u root -p --routines --triggers --events --databases movie_db > cinelog_dump.sql
```

## 7. Logins: normal users and the admin

Admin and normal accounts are stored in the same `account` table. The only difference is the `role` column: `'user'` (the default) or `'admin'`. Admins see the admin pages (manage movies, people, tags, plans, accounts, reports); normal users see the user pages.

- **Normal user:** click Register in the app. New accounts always get `role = 'user'` and one starter profile.
- **Admin:** the Register page cannot create admins. Either promote an existing account:

```sql
USE movie_db;
UPDATE account SET role = 'admin' WHERE username = 'your_username';
```

  or insert a new admin row directly:

```sql
USE movie_db;
INSERT INTO account (username, email, password, subscription_id, role)
VALUES ('admin', 'admin@cinelog.test', 'admin123', 1, 'admin');
INSERT INTO profile (account_id, profile_id, profile_name)
VALUES (LAST_INSERT_ID(), 1, 'Admin');
```

The accounts generated by the ETL all have `role = 'user'` and random passwords, so use the Register page or the SQL above to get a login you know.

The `password` value is stored exactly as the login code in `webapp/app/routes/auth.py` expects it (plain text in the current version).

## 8. Configure and run the web app

`config.py` reads these environment variables:

| Variable | Default | Meaning |
|---|---|---|
| `USE_MOCK` | `0` | `1` runs on in-memory dummy data (no MySQL needed); `0` uses MySQL |
| `DB_HOST` | `localhost` | MySQL host |
| `DB_PORT` | `3306` | MySQL port |
| `DB_USER` | `root` | MySQL user |
| `DB_PASSWORD` | (set your own) | MySQL password |
| `DB_NAME` | `movie_db` | Database name |
| `SECRET_KEY` | `dev-change-me` | Flask session key; set a random value |

Start the app from the `webapp/` folder.

macOS / Linux:

```bash
cd webapp
export USE_MOCK=0 DB_USER=root DB_PASSWORD='your-mysql-password' DB_NAME=movie_db SECRET_KEY='any-random-string'
python run.py
```

Windows PowerShell:

```powershell
cd webapp
$env:USE_MOCK="0"; $env:DB_USER="root"; $env:DB_PASSWORD="your-mysql-password"
$env:DB_NAME="movie_db"; $env:SECRET_KEY="any-random-string"
python run.py
```

Open **http://127.0.0.1:5000** in your browser.

### Quick try without a database (mock mode)

```bash
cd webapp
USE_MOCK=1 python run.py            # Windows PowerShell: $env:USE_MOCK="1"; python run.py
```

Mock logins: `demo / demo123` (user), `admin / admin123` (admin). Mock data lives in memory and resets every time the app restarts.

## 9. Check that it works

1. Log in as a normal user, pick a profile, search for a movie, rate it and record a watch.
2. In MySQL Workbench confirm the change:
   ```sql
   SELECT * FROM rating ORDER BY rating_date DESC LIMIT 5;
   SELECT * FROM watch_history ORDER BY watch_date DESC LIMIT 5;
   ```
3. Re-rate the same movie with a different score, then run `SELECT * FROM rating_history;` to see the trigger log the change.
4. Log in as the admin and open the admin pages (movies, people, tags, plans, accounts, reports).

## 10. Troubleshooting

| Symptom | Likely cause and fix |
|---|---|
| "Can't reach the database" | MySQL is not running, or `DB_HOST`, `DB_PORT`, `DB_USER` or `DB_PASSWORD` is wrong. Run `python test_db.py`-style connection checks or `mysql -u root -p` to confirm. |
| `Procedure sp_... does not exist` | `procedures.sql` was not run against `movie_db`. |
| "Wrong username or password" for a seeded account | ETL accounts use random Faker passwords. Register a new account or promote/insert your own (section 7). |
| Event tables stay empty | The event scheduler is off, or the event has not reached its first run time. See section 5. |
| `ModuleNotFoundError` | The virtual environment is not active, or `pip install` was skipped. |
| ETL cannot download datasets | Check your internet connection. If Kaggle asks for credentials, create a Kaggle account and follow https://www.kaggle.com/docs/api |