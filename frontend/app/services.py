"""Thin wrappers over stored procedures. Routes call these, never SQL.
Procedure names/params are the contract with the schema owner (see PROCEDURES.md)."""
from .db import call_proc, one, rows


# ---- accounts / auth
def get_login(username):            return one("sp_get_login", username)
def register(username, email, pw_hash, sub_id): call_proc("sp_register_account", username, email, pw_hash, sub_id)
def subscriptions():                return rows("sp_list_subscriptions")
def genres():                       return rows("sp_list_genres")
def tags():                         return rows("sp_list_tags")

# ---- profiles
def list_profiles(account_id):      return rows("sp_list_profiles", account_id)
def create_profile(account_id, name): call_proc("sp_create_profile", account_id, name)
def rename_profile(account_id, profile_id, name): call_proc("sp_rename_profile", account_id, profile_id, name)
def delete_profile(account_id, profile_id): call_proc("sp_delete_profile", account_id, profile_id)

# ---- movies
def search_movies(q, genre_id, limit, offset):
    sets = call_proc("sp_search_movies", q, genre_id, limit, offset)
    total = sets[1][0]["total"] if len(sets) > 1 and sets[1] else 0
    return (sets[0] if sets else []), total


def get_movie(movie_id, account_id, profile_id):
    s = call_proc("sp_get_movie", movie_id, account_id, profile_id)
    if not s or not s[0]:
        return None
    pad = s + [[]] * (6 - len(s))
    return dict(movie=pad[0][0], genres=pad[1], tags=pad[2], people=pad[3],
                my_rating=(pad[4] or [None])[0], my_watch=(pad[5] or [None])[0])


# ---- ratings / watch / favourites
# A profile is identified by (account_id, profile_id): profile_id only runs 1-4 inside an account.
def rate(aid, pid, movie_id, score): call_proc("sp_rate_movie", aid, pid, movie_id, score)
def delete_rating(aid, pid, movie_id): call_proc("sp_delete_rating", aid, pid, movie_id)
def my_ratings(aid, pid):           return rows("sp_my_ratings", aid, pid)
def record_watch(aid, pid, movie_id, pct): call_proc("sp_record_watch", aid, pid, movie_id, pct)
def history(aid, pid):              return rows("sp_get_history", aid, pid)
def delete_watch(aid, pid, movie_id): call_proc("sp_delete_watch", aid, pid, movie_id)


def favourites(aid, pid):
    s = call_proc("sp_get_favourites", aid, pid)
    s = s + [[]] * (2 - len(s))
    return {r["genre_id"] for r in s[0]}, {r["tag_id"] for r in s[1]}


def set_favourites(aid, pid, genre_csv, tag_csv): call_proc("sp_set_favourites", aid, pid, genre_csv, tag_csv)
def recommendations(aid, pid):      return rows("sp_recommend", aid, pid)

# ---- admin: movies / people / tags / subscriptions / accounts / reports
def add_movie(title, genre_csv):    call_proc("sp_add_movie", title, genre_csv)
def update_movie(mid, title, genre_csv): call_proc("sp_update_movie", mid, title, genre_csv)
def delete_movie(mid):              call_proc("sp_delete_movie", mid)
def list_people():                  return rows("sp_list_people")
def add_person(name, dob, nat, roles_csv): call_proc("sp_add_person", name, dob, nat, roles_csv)
def update_person(pid, name, dob, nat, roles_csv): call_proc("sp_update_person", pid, name, dob, nat, roles_csv)
def delete_person(pid):             call_proc("sp_delete_person", pid)
def add_tag(text):                  call_proc("sp_add_tag", text)
def update_tag(tid, text):          call_proc("sp_update_tag", tid, text)
def delete_tag(tid):                call_proc("sp_delete_tag", tid)
def add_subscription(plan, price):  call_proc("sp_add_subscription", plan, price)
def update_subscription(sid, plan, price): call_proc("sp_update_subscription", sid, plan, price)
def delete_subscription(sid):       call_proc("sp_delete_subscription", sid)
def list_accounts():                return rows("sp_list_accounts")
def delete_account(aid):            call_proc("sp_delete_account", aid)
def report_popularity():            return rows("sp_report_popularity")
def report_top_rated(min_ratings):  return rows("sp_report_top_rated", min_ratings)
