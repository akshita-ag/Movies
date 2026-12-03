from flask import Blueprint, abort, flash, redirect, render_template, request, session, url_for

from .. import services as svc
from .. import validators as V
from ..db import AppError
from .auth import login_required, profile_required

bp = Blueprint("user", __name__)
PER_PAGE = 12


@bp.route("/")
def home():
    if "account_id" not in session:
        return redirect(url_for("auth.login"))
    if session.get("role") == "admin":
        return redirect(url_for("admin.movies"))
    return redirect(url_for("user.movies" if "profile_id" in session else "user.profiles"))


# ---- profiles
@bp.route("/profiles", methods=["GET", "POST"])
@login_required
def profiles():
    if request.method == "POST":
        svc.create_profile(session["account_id"], V.required(request.form.get("name"), "Profile name", 50))
        flash("Profile created.")
        return redirect(url_for("user.profiles"))
    return render_template("profiles.html", profiles=svc.list_profiles(session["account_id"]))


@bp.route("/profiles/<int:pid>/select", methods=["POST"])
@login_required
def select_profile(pid):
    mine = {p["profile_id"]: p for p in svc.list_profiles(session["account_id"])}
    if pid not in mine:
        raise AppError("That profile isn't on your account.")
    session["profile_id"], session["profile_name"] = pid, mine[pid]["profile_name"]
    return redirect(url_for("user.movies"))


@bp.route("/profiles/<int:pid>/rename", methods=["POST"])
@login_required
def rename_profile(pid):
    name = V.required(request.form.get("name"), "Profile name", 50)
    svc.rename_profile(session["account_id"], pid, name)
    if session.get("profile_id") == pid:
        session["profile_name"] = name
    flash("Profile renamed.")
    return redirect(url_for("user.profiles"))


@bp.route("/profiles/<int:pid>/delete", methods=["POST"])
@login_required
def delete_profile(pid):
    svc.delete_profile(session["account_id"], pid)
    if session.get("profile_id") == pid:
        session.pop("profile_id", None), session.pop("profile_name", None)
    flash("Profile deleted along with its ratings and history.")
    return redirect(url_for("user.profiles"))


# ---- browse
@bp.route("/movies")
@profile_required
def movies():
    q = request.args.get("q", "").strip()
    genre = request.args.get("genre", type=int)
    page = max(request.args.get("page", 1, type=int), 1)
    items, total = svc.search_movies(q, genre, PER_PAGE, (page - 1) * PER_PAGE)
    pages = max((total + PER_PAGE - 1) // PER_PAGE, 1)
    return render_template("movies.html", items=items, total=total, page=page, pages=pages,
                           q=q, genre=genre, genres=svc.genres())


@bp.route("/movies/<int:mid>")
@profile_required
def movie(mid):
    data = svc.get_movie(mid, session["profile_id"])
    if not data:
        abort(404)
    return render_template("movie_detail.html", **data)


@bp.route("/movies/<int:mid>/rate", methods=["POST"])
@profile_required
def rate(mid):
    svc.rate(session["profile_id"], mid, V.score(request.form.get("score")))
    flash("Rating saved.")
    return redirect(url_for("user.movie", mid=mid))


@bp.route("/movies/<int:mid>/rate/delete", methods=["POST"])
@profile_required
def delete_rating(mid):
    svc.delete_rating(session["profile_id"], mid)
    flash("Rating removed.")
    return redirect(request.referrer or url_for("user.movie", mid=mid))


@bp.route("/movies/<int:mid>/watch", methods=["POST"])
@profile_required
def watch(mid):
    svc.record_watch(session["profile_id"], mid, V.percent(request.form.get("completion")))
    flash("Watch logged.")
    return redirect(url_for("user.movie", mid=mid))


@bp.route("/movies/<int:mid>/watch/delete", methods=["POST"])
@profile_required
def delete_watch(mid):
    svc.delete_watch(session["profile_id"], mid)
    flash("Removed from your history.")
    return redirect(url_for("user.history"))


# ---- my stuff
@bp.route("/history")
@profile_required
def history():
    pid = session["profile_id"]
    return render_template("history.html", history=svc.history(pid), ratings=svc.my_ratings(pid))


@bp.route("/favourites", methods=["GET", "POST"])
@profile_required
def favourites():
    pid = session["profile_id"]
    if request.method == "POST":
        svc.set_favourites(pid, V.id_csv(request.form.getlist("genres"), "Genres"),
                           V.id_csv(request.form.getlist("tags"), "Tags"))
        flash("Favourites saved.")
        return redirect(url_for("user.favourites"))
    fg, ft = svc.favourites(pid)
    return render_template("favourites.html", genres=svc.genres(), tags=svc.tags(), fav_genres=fg, fav_tags=ft)


@bp.route("/recommendations")
@profile_required
def recommendations():
    return render_template("recommendations.html", items=svc.recommendations(session["profile_id"]))
