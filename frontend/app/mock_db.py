"""In-memory stand-in for the MySQL stored procedures (USE_MOCK=1).
Each @proc mirrors a real procedure: same name, same args, same result-set shape.
Logins in mock mode: demo / demo123 (user), admin / admin123 (admin)."""
import itertools
import random
from datetime import date

from werkzeug.security import generate_password_hash

from .db import AppError

PROCS = {}


def proc(name):
    def deco(fn):
        PROCS[name] = fn
        return fn
    return deco


def dispatch(name, args):
    if name not in PROCS:
        raise AppError(f"Procedure {name} isn't available yet.")
    return PROCS[name](*args)


# ------------------------------------------------------------------ seed data
GENRES = ["Action", "Adventure", "Animation", "Children's", "Comedy", "Crime", "Documentary", "Drama",
          "Fantasy", "Film-Noir", "Horror", "Musical", "Mystery", "Romance", "Sci-Fi", "Thriller", "War", "Western"]
GN = {i + 1: g for i, g in enumerate(GENRES)}
GID = {g: i for i, g in GN.items()}
SEED_MOVIES = [
    ("The Matrix", ["Action", "Sci-Fi"]), ("Toy Story", ["Animation", "Children's", "Comedy"]),
    ("Heat", ["Action", "Crime", "Thriller"]), ("Casablanca", ["Drama", "Romance", "War"]),
    ("Alien", ["Horror", "Sci-Fi"]), ("Fargo", ["Crime", "Thriller", "Comedy"]),
    ("The Godfather", ["Crime", "Drama"]), ("Spirited Away", ["Animation", "Fantasy", "Adventure"]),
    ("Se7en", ["Crime", "Mystery", "Thriller"]), ("Unforgiven", ["Western", "Drama"]),
    ("Back to the Future", ["Adventure", "Comedy", "Sci-Fi"]), ("Chinatown", ["Film-Noir", "Mystery"]),
    ("Pulp Fiction", ["Crime", "Drama"]), ("The Lion King", ["Animation", "Musical", "Children's"]),
    ("Saving Private Ryan", ["Action", "War", "Drama"]), ("Blade Runner", ["Sci-Fi", "Film-Noir"]),
    ("Amelie", ["Comedy", "Romance"]), ("Jaws", ["Horror", "Thriller"]),
    ("La La Land", ["Musical", "Romance", "Drama"]), ("Free Solo", ["Documentary"]),
    ("Seven Samurai", ["Action", "Drama"]), ("Get Out", ["Horror", "Mystery"]),
    ("The Princess Bride", ["Adventure", "Fantasy", "Romance"]), ("Inception", ["Action", "Sci-Fi", "Thriller"]),
    ("Coco", ["Animation", "Fantasy", "Musical"]), ("Zodiac", ["Crime", "Mystery"]),
    ("Whiplash", ["Drama", "Musical"]), ("The Searchers", ["Western", "Adventure"]),
]
TAGS = ["classic", "twist ending", "visually stunning", "family night", "slow burn", "based on a true story",
        "great soundtrack", "dark humor"]

_ids = {k: itertools.count(1) for k in ("account", "profile", "movie", "person", "tag", "sub")}
D = dict(subs={}, accounts={}, profiles={}, movies={}, people={}, tags={}, ratings={}, watch={},
         fav_genres={}, fav_tags={})


def _seed():
    for plan, price in [("Basic", 7.99), ("Standard", 12.99), ("Premium", 17.99)]:
        i = next(_ids["sub"]); D["subs"][i] = dict(subscription_id=i, plan_name=plan, monthly_price=price)
    for t in TAGS:
        i = next(_ids["tag"]); D["tags"][i] = dict(tag_id=i, tag_text=t)
    rnd = random.Random(7)
    for title, gs in SEED_MOVIES:
        i = next(_ids["movie"])
        D["movies"][i] = dict(movie_id=i, title=title, genre_ids=[GID[g] for g in gs],
                              tag_ids=rnd.sample(list(D["tags"]), 2))
    for name, nat, roles in [("Keanu Reeves", "Canadian", ["Actor"]), ("Greta Gerwig", "American", ["Director", "Actor"]),
                             ("Hayao Miyazaki", "Japanese", ["Director"]), ("Kathleen Kennedy", "American", ["Producer"]),
                             ("Tom Hanks", "American", ["Actor", "Producer"])]:
        i = next(_ids["person"])
        D["people"][i] = dict(person_id=i, name=name, dob=date(1960 + i, 3, 1).isoformat(), nationality=nat, roles=roles)
    for user, email, role, sub, pw in [("admin", "admin@cinelog.test", "admin", 3, "admin123"),
                                       ("demo", "demo@cinelog.test", "user", 2, "demo123"),
                                       ("alex", "alex@cinelog.test", "user", 1, "alex123")]:
        a = next(_ids["account"])
        D["accounts"][a] = dict(account_id=a, username=user, email=email, role=role, subscription_id=sub,
                                password_hash=generate_password_hash(pw))
    for acct, names in [(2, ["Hitesh", "Guest"]), (3, ["Alex"])]:
        for n in names:
            p = next(_ids["profile"]); D["profiles"][p] = dict(profile_id=p, account_id=acct, profile_name=n)
    for fake in range(100, 106):                       # fake raters so averages exist
        for m in rnd.sample(list(D["movies"]), 14):
            D["ratings"][(fake, m)] = dict(score=rnd.choice([2.5, 3, 3.5, 4, 4.5, 5]), date=date.today().isoformat())
            D["watch"][(fake, m)] = dict(date=date.today().isoformat(), completion=rnd.randint(40, 100), count=rnd.randint(1, 3))


_seed()


# ------------------------------------------------------------------ helpers
def _avg(mid):
    sc = [r["score"] for (_, m), r in D["ratings"].items() if m == mid]
    return (round(sum(sc) / len(sc), 2) if sc else None), len(sc)


def _card(m):
    avg, n = _avg(m["movie_id"])
    return dict(movie_id=m["movie_id"], title=m["title"], genres=", ".join(GN[g] for g in m["genre_ids"]),
                avg_score=avg, rating_count=n)


def _ids_from_csv(s):
    return [int(x) for x in (s or "").split(",") if x]


def _dup(items, key, value, msg, skip=None):
    if any(i[key].lower() == value.lower() and i is not skip for i in items):
        raise AppError(msg)


# ------------------------------------------------------------------ accounts
@proc("sp_get_login")
def _(username):
    a = next((a for a in D["accounts"].values() if a["username"].lower() == username.lower()), None)
    return [[dict(a)] if a else []]


@proc("sp_register_account")
def _(username, email, pw_hash, sub_id):
    _dup(D["accounts"].values(), "username", username, "That username is taken.")
    _dup(D["accounts"].values(), "email", email, "That email is already registered.")
    if sub_id not in D["subs"]:
        raise AppError("Choose a valid plan.")
    a = next(_ids["account"])
    D["accounts"][a] = dict(account_id=a, username=username, email=email, role="user",
                            subscription_id=sub_id, password_hash=pw_hash)
    p = next(_ids["profile"])
    D["profiles"][p] = dict(profile_id=p, account_id=a, profile_name=username)   # min. 1 profile
    return []


@proc("sp_list_subscriptions")
def _(): return [sorted(D["subs"].values(), key=lambda s: s["monthly_price"])]


@proc("sp_list_genres")
def _(): return [[dict(genre_id=i, genre_name=g) for i, g in GN.items()]]


@proc("sp_list_tags")
def _(): return [sorted(D["tags"].values(), key=lambda t: t["tag_text"])]


# ------------------------------------------------------------------ profiles
def _mine(account_id):
    return [p for p in D["profiles"].values() if p["account_id"] == account_id]


@proc("sp_list_profiles")
def _(account_id): return [[dict(p) for p in _mine(account_id)]]


@proc("sp_create_profile")
def _(account_id, name):
    if len(_mine(account_id)) >= 4:
        raise AppError("An account can have at most 4 profiles.")
    _dup(_mine(account_id), "profile_name", name, "You already have a profile with that name.")
    p = next(_ids["profile"]); D["profiles"][p] = dict(profile_id=p, account_id=account_id, profile_name=name)
    return []


@proc("sp_rename_profile")
def _(account_id, profile_id, name):
    p = D["profiles"].get(profile_id)
    if not p or p["account_id"] != account_id:
        raise AppError("That profile isn't on your account.")
    _dup(_mine(account_id), "profile_name", name, "You already have a profile with that name.", skip=p)
    p["profile_name"] = name
    return []


def _purge_profile(pid):
    D["profiles"].pop(pid, None)
    for store in ("ratings", "watch"):
        for k in [k for k in D[store] if k[0] == pid]:
            del D[store][k]
    D["fav_genres"].pop(pid, None); D["fav_tags"].pop(pid, None)


@proc("sp_delete_profile")
def _(account_id, profile_id):
    p = D["profiles"].get(profile_id)
    if not p or p["account_id"] != account_id:
        raise AppError("That profile isn't on your account.")
    if len(_mine(account_id)) <= 1:
        raise AppError("An account must keep at least one profile.")
    _purge_profile(profile_id)
    return []


# ------------------------------------------------------------------ movies
@proc("sp_search_movies")
def _(q, genre_id, limit, offset):
    hits = [m for m in D["movies"].values()
            if (not q or q.lower() in m["title"].lower()) and (not genre_id or genre_id in m["genre_ids"])]
    hits.sort(key=lambda m: m["title"])
    return [[_card(m) for m in hits[offset:offset + limit]], [dict(total=len(hits))]]


@proc("sp_get_movie")
def _(movie_id, profile_id):
    m = D["movies"].get(movie_id)
    if not m:
        return [[]]
    people = [dict(name=p["name"], roles=", ".join(p["roles"])) for p in list(D["people"].values())[: 2 + movie_id % 3]]
    r, w = D["ratings"].get((profile_id, movie_id)), D["watch"].get((profile_id, movie_id))
    return [[_card(m)],
            [dict(genre_id=g, genre_name=GN[g]) for g in m["genre_ids"]],
            [D["tags"][t] for t in m["tag_ids"] if t in D["tags"]],
            people,
            [dict(score=r["score"], rating_date=r["date"])] if r else [],
            [dict(watch_date=w["date"], completion_percent=w["completion"], watch_count=w["count"])] if w else []]


# ------------------------------------------------------------------ ratings / watch / favourites
@proc("sp_rate_movie")
def _(profile_id, movie_id, score):
    if movie_id not in D["movies"]:
        raise AppError("That movie doesn't exist.")
    D["ratings"][(profile_id, movie_id)] = dict(score=score, date=date.today().isoformat())
    return []


@proc("sp_delete_rating")
def _(profile_id, movie_id):
    D["ratings"].pop((profile_id, movie_id), None)
    return []


@proc("sp_my_ratings")
def _(profile_id):
    return [[dict(movie_id=m, title=D["movies"][m]["title"], score=r["score"], rating_date=r["date"])
             for (p, m), r in D["ratings"].items() if p == profile_id and m in D["movies"]]]


@proc("sp_record_watch")
def _(profile_id, movie_id, pct):
    if movie_id not in D["movies"]:
        raise AppError("That movie doesn't exist.")
    w = D["watch"].get((profile_id, movie_id))
    if w:
        w.update(count=w["count"] + 1, completion=pct, date=date.today().isoformat())
    else:
        D["watch"][(profile_id, movie_id)] = dict(count=1, completion=pct, date=date.today().isoformat())
    return []


@proc("sp_get_history")
def _(profile_id):
    return [sorted([dict(movie_id=m, title=D["movies"][m]["title"], watch_date=w["date"],
                         completion_percent=w["completion"], watch_count=w["count"])
                    for (p, m), w in D["watch"].items() if p == profile_id and m in D["movies"]],
                   key=lambda r: r["watch_date"], reverse=True)]


@proc("sp_delete_watch")
def _(profile_id, movie_id):
    D["watch"].pop((profile_id, movie_id), None)
    return []


@proc("sp_get_favourites")
def _(profile_id):
    return [[dict(genre_id=g) for g in D["fav_genres"].get(profile_id, [])],
            [dict(tag_id=t) for t in D["fav_tags"].get(profile_id, [])]]


@proc("sp_set_favourites")
def _(profile_id, genre_csv, tag_csv):
    D["fav_genres"][profile_id] = _ids_from_csv(genre_csv)
    D["fav_tags"][profile_id] = _ids_from_csv(tag_csv)
    return []


@proc("sp_recommend")
def _(profile_id):
    fg, ft = set(D["fav_genres"].get(profile_id, [])), set(D["fav_tags"].get(profile_id, []))
    seen = {m for (p, m) in D["watch"] if p == profile_id}
    pool = [m for m in D["movies"].values() if m["movie_id"] not in seen]
    scored = []
    for m in pool:
        overlap = len(fg & set(m["genre_ids"])) * 2 + len(ft & set(m["tag_ids"]))
        scored.append((overlap, _avg(m["movie_id"])[0] or 0, m))
    scored.sort(key=lambda t: (t[0], t[1]), reverse=True)
    return [[_card(m) for _, _, m in scored[:12]]]


# ------------------------------------------------------------------ admin: movies
def _set_genres(m, csv):
    ids = _ids_from_csv(csv)
    if not ids or any(g not in GN for g in ids):
        raise AppError("A movie needs at least one valid genre.")
    m["genre_ids"] = ids


@proc("sp_add_movie")
def _(title, genre_csv):
    _dup(D["movies"].values(), "title", title, "A movie with that title already exists.")
    i = next(_ids["movie"]); m = dict(movie_id=i, title=title, genre_ids=[], tag_ids=[])
    _set_genres(m, genre_csv); D["movies"][i] = m
    return []


@proc("sp_update_movie")
def _(mid, title, genre_csv):
    m = D["movies"].get(mid)
    if not m:
        raise AppError("That movie doesn't exist.")
    _dup(D["movies"].values(), "title", title, "A movie with that title already exists.", skip=m)
    _set_genres(m, genre_csv); m["title"] = title
    return []


@proc("sp_delete_movie")
def _(mid):
    D["movies"].pop(mid, None)
    for store in ("ratings", "watch"):
        for k in [k for k in D[store] if k[1] == mid]:
            del D[store][k]
    return []


# ------------------------------------------------------------------ admin: people / tags / subs
@proc("sp_list_people")
def _(): return [[dict(p, roles_text=", ".join(p["roles"])) for p in D["people"].values()]]


@proc("sp_add_person")
def _(name, dob, nat, roles_csv):
    i = next(_ids["person"])
    D["people"][i] = dict(person_id=i, name=name, dob=dob, nationality=nat, roles=roles_csv.split(","))
    return []


@proc("sp_update_person")
def _(pid, name, dob, nat, roles_csv):
    p = D["people"].get(pid)
    if not p:
        raise AppError("That person doesn't exist.")
    p.update(name=name, dob=dob, nationality=nat, roles=roles_csv.split(","))
    return []


@proc("sp_delete_person")
def _(pid):
    D["people"].pop(pid, None)
    return []


@proc("sp_add_tag")
def _(text):
    _dup(D["tags"].values(), "tag_text", text, "That tag already exists.")
    i = next(_ids["tag"]); D["tags"][i] = dict(tag_id=i, tag_text=text)
    return []


@proc("sp_update_tag")
def _(tid, text):
    t = D["tags"].get(tid)
    if not t:
        raise AppError("That tag doesn't exist.")
    _dup(D["tags"].values(), "tag_text", text, "That tag already exists.", skip=t)
    t["tag_text"] = text
    return []


@proc("sp_delete_tag")
def _(tid):
    D["tags"].pop(tid, None)
    return []


@proc("sp_add_subscription")
def _(plan, price):
    _dup(D["subs"].values(), "plan_name", plan, "That plan already exists.")
    i = next(_ids["sub"]); D["subs"][i] = dict(subscription_id=i, plan_name=plan, monthly_price=price)
    return []


@proc("sp_update_subscription")
def _(sid, plan, price):
    s = D["subs"].get(sid)
    if not s:
        raise AppError("That plan doesn't exist.")
    _dup(D["subs"].values(), "plan_name", plan, "That plan already exists.", skip=s)
    s.update(plan_name=plan, monthly_price=price)
    return []


@proc("sp_delete_subscription")
def _(sid):
    if any(a["subscription_id"] == sid for a in D["accounts"].values()):
        raise AppError("This plan is in use by accounts, so it can't be deleted.")
    D["subs"].pop(sid, None)
    return []


# ------------------------------------------------------------------ admin: accounts / reports
@proc("sp_list_accounts")
def _():
    return [[dict(account_id=a["account_id"], username=a["username"], email=a["email"], role=a["role"],
                  plan_name=D["subs"][a["subscription_id"]]["plan_name"],
                  profile_count=len(_mine(a["account_id"]))) for a in D["accounts"].values()]]


@proc("sp_delete_account")
def _(aid):
    a = D["accounts"].get(aid)
    if a and a["role"] == "admin":
        raise AppError("Admin accounts can't be deleted here.")
    for p in _mine(aid):
        _purge_profile(p["profile_id"])
    D["accounts"].pop(aid, None)
    return []


@proc("sp_report_popularity")
def _():
    out = []
    for m in D["movies"].values():
        ws = [w for (_, mid), w in D["watch"].items() if mid == m["movie_id"]]
        out.append(dict(title=m["title"], viewers=len(ws), total_watches=sum(w["count"] for w in ws)))
    return [sorted(out, key=lambda r: (r["total_watches"], r["viewers"]), reverse=True)[:10]]


@proc("sp_report_top_rated")
def _(min_ratings):
    out = []
    for m in D["movies"].values():
        avg, n = _avg(m["movie_id"])
        if avg is not None and n >= min_ratings:
            out.append(dict(title=m["title"], avg_score=avg, rating_count=n))
    return [sorted(out, key=lambda r: (r["avg_score"], r["rating_count"]), reverse=True)[:10]]
