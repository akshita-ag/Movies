import os
import json
import random
import sys
from datetime import datetime, timedelta
import pandas as pd
import kagglehub
from faker import Faker
import mysql.connector

fake = Faker()
Faker.seed(42)
random.seed(42)

# ==============================================================================
# 1. Download & Prepare Kaggle Datasets
# ==============================================================================
path_movielens = kagglehub.dataset_download("grouplens/movielens-latest-small")
print("MovieLens path:", path_movielens)

path_tmdb = kagglehub.dataset_download("tmdb/tmdb-movie-metadata")
print("TMDB path:", path_tmdb)

ml_movies = pd.read_csv(os.path.join(path_movielens, "movies.csv"))
ml_links = pd.read_csv(os.path.join(path_movielens, "links.csv"))
ml_tags = pd.read_csv(os.path.join(path_movielens, "tags.csv"))
tmdb_credits = pd.read_csv(os.path.join(path_tmdb, "tmdb_5000_credits.csv"))

VALID_GENRES = {
    'Action', 'Adventure', 'Animation', "Children's", 'Comedy',
    'Crime', 'Documentary', 'Drama', 'Fantasy', 'Film-Noir',
    'Horror', 'Musical', 'Mystery', 'Romance', 'Sci-Fi',
    'Thriller', 'War', 'Western'
}

def parse_genres(genre_str):
    if pd.isna(genre_str):
        return []
    out = []
    for g in genre_str.split('|'):
        g_clean = "Children's" if g.strip() == "Children" else g.strip()
        if g_clean in VALID_GENRES:
            out.append(g_clean)
    return out

ml_movies['parsed_genres'] = ml_movies['genres'].apply(parse_genres)
ml_movies = ml_movies[ml_movies['parsed_genres'].map(len) > 0]

ml_links = ml_links.dropna(subset=['tmdbId']).copy()
ml_links['tmdbId'] = ml_links['tmdbId'].astype(int)

merged = (
    ml_movies
    .merge(ml_links[['movieId', 'tmdbId']], on='movieId')
    .merge(tmdb_credits[['movie_id', 'cast', 'crew']], left_on='tmdbId', right_on='movie_id')
)

valid_rows = []
people_dict = {}
movie_person_pairs = set()

for _, row in merged.iterrows():
    if len(valid_rows) >= 1000:
        break

    m_id = int(row['movieId'])
    cast_list = json.loads(row['cast']) if pd.notna(row['cast']) else []
    crew_list = json.loads(row['crew']) if pd.notna(row['crew']) else []

    row_people = []
    for c in cast_list[:8]:
        row_people.append((int(c['id']), c['name'].strip()[:128], 'actor'))

    for cr in crew_list:
        job = cr.get('job', '')
        if job == 'Director':
            row_people.append((int(cr['id']), cr['name'].strip()[:128], 'director'))
        elif job == 'Producer':
            row_people.append((int(cr['id']), cr['name'].strip()[:128], 'producer'))

    if not row_people:
        continue

    valid_rows.append(row)
    for pid, name, role in row_people:
        if pid not in people_dict:
            people_dict[pid] = {
                'name': name,
                'dob': fake.date_of_birth(minimum_age=22, maximum_age=85),
                'nationality': fake.country()[:128],
                'is_actor': False,
                'is_director': False,
                'is_producer': False
            }
        people_dict[pid][f'is_{role}'] = True
        movie_person_pairs.add((m_id, pid))

selected_movies_df = pd.DataFrame(valid_rows)
selected_movie_ids = set(selected_movies_df['movieId'].astype(int))
print(f"Prepared {len(selected_movies_df)} movies and {len(people_dict)} people.")

# ==============================================================================
# 2. Connect to MySQL
# ==============================================================================
user = input("username: ").strip()
pwd = input("password: ").strip()

try:
    conn = mysql.connector.connect(
        host="localhost",
        user=user,
        password=pwd,
        database="movie_db",
        use_pure=True,
        ssl_disabled=True
    )
    print("Connected Successfully")
except mysql.connector.Error as err:
    print(f"Login failed: {err}")
    sys.exit(1)

cursor = conn.cursor()

# ==============================================================================
# PHASE 1: Seed Independent Strong Entities
# ==============================================================================
cursor.executemany(
    "INSERT IGNORE INTO subscription (plan_name, monthly_price) VALUES (%s, %s)",
    [('Basic', 8.99), ('Standard', 13.99), ('Premium', 17.99)]
)
conn.commit()
cursor.execute("SELECT subscription_id FROM subscription")
sub_ids = [r[0] for r in cursor.fetchall()]

cursor.executemany(
    "INSERT IGNORE INTO genre (genre_name) VALUES (%s)",
    [(g,) for g in sorted(VALID_GENRES)]
)
conn.commit()
cursor.execute("SELECT genre_name, genre_id FROM genre")
genre_map = dict(cursor.fetchall())

cursor.executemany(
    "INSERT IGNORE INTO movie (movie_id, title) VALUES (%s, %s)",
    [(int(r['movieId']), str(r['title'])[:256]) for _, r in selected_movies_df.iterrows()]
)
conn.commit()

filtered_tags = ml_tags[ml_tags['movieId'].isin(selected_movie_ids)].dropna(subset=['tag']).copy()
filtered_tags['clean_tag'] = filtered_tags['tag'].astype(str).str.strip().str.lower().str[:128]
filtered_tags = filtered_tags[filtered_tags['clean_tag'] != '']

cursor.executemany(
    "INSERT IGNORE INTO tag (tag_text) VALUES (%s)",
    [(t,) for t in sorted(filtered_tags['clean_tag'].unique())]
)
conn.commit()
cursor.execute("SELECT tag_text, tag_id FROM tag")
tag_map = dict(cursor.fetchall())

cursor.executemany(
    """
    INSERT IGNORE INTO person
    (person_id, name, dob, nationality, is_actor, is_director, is_producer)
    VALUES (%s, %s, %s, %s, %s, %s, %s)
    """,
    [
        (pid, info['name'], info['dob'], info['nationality'], info['is_actor'], info['is_director'], info['is_producer'])
        for pid, info in people_dict.items()
    ]
)
conn.commit()

# ==============================================================================
# PHASE 2: Generate & Load Accounts + Weak Entity Profiles (~500 Profiles)
# ==============================================================================
cursor.execute("DELETE FROM account")
conn.commit()

TARGET_PROFILES = 500
used_usernames = set()
used_emails = set()
account_rows = []

while len(account_rows) < 210:
    uname = fake.user_name().lower()[:64]
    email = fake.unique.email().lower()[:128]
    if uname in used_usernames or email in used_emails:
        continue
    used_usernames.add(uname)
    used_emails.add(email)
    account_rows.append((uname, email, fake.password(length=12), random.choice(sub_ids)))

cursor.executemany(
    "INSERT IGNORE INTO account (username, email, password, subscription_id) VALUES (%s, %s, %s, %s)",
    account_rows
)
conn.commit()

cursor.execute("SELECT account_id FROM account")
account_ids = [r[0] for r in cursor.fetchall()]

profile_rows = []
global_profile_id = 1
for acc_id in account_ids:
    if len(profile_rows) >= TARGET_PROFILES:
        break
    num_profiles = min(random.randint(1, 4), TARGET_PROFILES - len(profile_rows))
    used_pnames = set()
    for _ in range(num_profiles):
        pname = fake.first_name()[:64]
        while pname in used_pnames:
            pname = f"{fake.first_name()}_{global_profile_id}"[:64]
        used_pnames.add(pname)
        profile_rows.append((acc_id, global_profile_id, pname))
        global_profile_id += 1

cursor.executemany(
    "INSERT IGNORE INTO profile (account_id, profile_id, profile_name) VALUES (%s, %s, %s)",
    profile_rows
)
conn.commit()

# ==============================================================================
# PHASE 3: Load Bridge Tables & User Activity (Ratings + Watch History)
# ==============================================================================
mg_pairs = {(int(r['movieId']), genre_map[g]) for _, r in selected_movies_df.iterrows() for g in r['parsed_genres']}
cursor.executemany("INSERT IGNORE INTO movie_genre (movie_id, genre_id) VALUES (%s, %s)", list(mg_pairs))

mt_pairs = {
    (int(r['movieId']), tag_map[r['clean_tag']])
    for _, r in filtered_tags.iterrows()
    if r['clean_tag'] in tag_map
}
cursor.executemany("INSERT IGNORE INTO movie_tag (movie_id, tag_id) VALUES (%s, %s)", list(mt_pairs))
cursor.executemany("INSERT IGNORE INTO movie_person (movie_id, person_id) VALUES (%s, %s)", list(movie_person_pairs))
conn.commit()

# Query exact committed IDs directly from MySQL
cursor.execute("SELECT account_id, profile_id FROM profile")
committed_profiles = cursor.fetchall()

cursor.execute("SELECT genre_id FROM genre")
all_genre_ids = [r[0] for r in cursor.fetchall()]

cursor.execute("SELECT tag_id FROM tag")
all_tag_ids = [r[0] for r in cursor.fetchall()]

cursor.execute("SELECT movie_id FROM movie")
all_movie_ids_list = [r[0] for r in cursor.fetchall()]

pg_rows, pt_rows, rating_rows, watch_rows = [], [], [], []
VALID_SCORES = [0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 4.5, 5.0]
now = datetime.now()

for acc_id, p_id in committed_profiles:
    for g_id in random.sample(all_genre_ids, k=min(random.randint(1, 4), len(all_genre_ids))):
        pg_rows.append((acc_id, p_id, g_id))

    if all_tag_ids:
        for t_id in random.sample(all_tag_ids, k=min(random.randint(0, 5), len(all_tag_ids))):
            pt_rows.append((acc_id, p_id, t_id))

    for m_id in random.sample(all_movie_ids_list, k=min(random.randint(10, 25), len(all_movie_ids_list))):
        w_date = now - timedelta(days=random.randint(1, 365), hours=random.randint(0, 23))
        watch_rows.append((acc_id, p_id, m_id, w_date, random.randint(10, 100), random.randint(1, 4)))

        if random.random() < 0.6:
            r_date = w_date + timedelta(minutes=random.randint(5, 120))
            rating_rows.append((acc_id, p_id, m_id, random.choice(VALID_SCORES), r_date))

cursor.executemany(
    "INSERT IGNORE INTO profile_genre (account_id, profile_id, genre_id) VALUES (%s, %s, %s)",
    pg_rows
)
cursor.executemany(
    "INSERT IGNORE INTO profile_tag (account_id, profile_id, tag_id) VALUES (%s, %s, %s)",
    pt_rows
)
cursor.executemany(
    "INSERT IGNORE INTO watch_history (account_id, profile_id, movie_id, watch_date, completion_percent, watch_count) VALUES (%s, %s, %s, %s, %s, %s)",
    watch_rows
)
cursor.executemany(
    "INSERT IGNORE INTO rating (account_id, profile_id, movie_id, score, rating_date) VALUES (%s, %s, %s, %s, %s)",
    rating_rows
)
conn.commit()

# ==============================================================================
# 4. Print Final Row Counts
# ==============================================================================
print("\n--- Final Row Counts ---")
for tbl in [
    "subscription", "genre", "tag", "movie", "person",
    "account", "profile", "movie_genre", "movie_tag",
    "movie_person", "profile_genre", "profile_tag",
    "rating", "watch_history"
]:
    cursor.execute(f"SELECT COUNT(*) FROM {tbl}")
    print(f"{tbl:<16}: {cursor.fetchone()[0]}")

cursor.close()
conn.close()