import os

# USE_MOCK=1 runs the app on in-memory dummy data (no MySQL needed).
# Set USE_MOCK=0 once the team's database dump is loaded.
USE_MOCK = os.getenv("USE_MOCK", "0") == "1"
SECRET_KEY = os.getenv("SECRET_KEY", "dev-change-me")
DB = dict(
    host=os.getenv("DB_HOST", "localhost"),
    port=int(os.getenv("DB_PORT", "3306")),
    user=os.getenv("DB_USER", "root"),
    password=os.getenv("DB_PASSWORD", "admin"),
    database=os.getenv("DB_NAME", "movie_db"),
)
