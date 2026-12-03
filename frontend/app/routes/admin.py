from flask import Blueprint, flash, redirect, render_template, request, url_for

from .. import services as svc
from .. import validators as V
from .auth import admin_required

bp = Blueprint("admin", __name__, url_prefix="/admin")
ROLES = ["Actor", "Director", "Producer"]
PER_PAGE = 20


def done(msg, endpoint):
    flash(msg)
    return redirect(url_for(endpoint))


# ---- movies
@bp.route("/movies")
@admin_required
def movies():
    q = request.args.get("q", "").strip()
    page = max(request.args.get("page", 1, type=int), 1)
    items, total = svc.search_movies(q, None, PER_PAGE, (page - 1) * PER_PAGE)
    return render_template("admin_movies.html", items=items, total=total, page=page, q=q,
                           pages=max((total + PER_PAGE - 1) // PER_PAGE, 1), genres=svc.genres())


@bp.route("/movies/add", methods=["POST"])
@admin_required
def add_movie():
    f = request.form
    svc.add_movie(V.required(f.get("title"), "Title", 255), V.id_csv(f.getlist("genres"), "Genres", 1))
    return done("Movie added.", "admin.movies")


@bp.route("/movies/<int:mid>/update", methods=["POST"])
@admin_required
def update_movie(mid):
    f = request.form
    svc.update_movie(mid, V.required(f.get("title"), "Title", 255), V.id_csv(f.getlist("genres"), "Genres", 1))
    return done("Movie updated.", "admin.movies")


@bp.route("/movies/<int:mid>/delete", methods=["POST"])
@admin_required
def delete_movie(mid):
    svc.delete_movie(mid)
    return done("Movie deleted.", "admin.movies")


# ---- people
@bp.route("/people")
@admin_required
def people():
    return render_template("admin_people.html", people=svc.list_people(), roles=ROLES)


def _person_args(f):
    roles = [r for r in f.getlist("roles") if r in ROLES]
    if not roles:
        from ..db import AppError
        raise AppError("Pick at least one role: actor, director or producer.")
    return (V.required(f.get("name"), "Name", 100), V.date_str(f.get("dob"), "Date of birth"),
            V.required(f.get("nationality"), "Nationality", 60), ",".join(roles))


@bp.route("/people/add", methods=["POST"])
@admin_required
def add_person():
    svc.add_person(*_person_args(request.form))
    return done("Person added.", "admin.people")


@bp.route("/people/<int:pid>/update", methods=["POST"])
@admin_required
def update_person(pid):
    svc.update_person(pid, *_person_args(request.form))
    return done("Person updated.", "admin.people")


@bp.route("/people/<int:pid>/delete", methods=["POST"])
@admin_required
def delete_person(pid):
    svc.delete_person(pid)
    return done("Person deleted.", "admin.people")


# ---- tags
@bp.route("/tags")
@admin_required
def tags():
    return render_template("admin_tags.html", tags=svc.tags())


@bp.route("/tags/add", methods=["POST"])
@admin_required
def add_tag():
    svc.add_tag(V.required(request.form.get("text"), "Tag", 50))
    return done("Tag added.", "admin.tags")


@bp.route("/tags/<int:tid>/update", methods=["POST"])
@admin_required
def update_tag(tid):
    svc.update_tag(tid, V.required(request.form.get("text"), "Tag", 50))
    return done("Tag updated.", "admin.tags")


@bp.route("/tags/<int:tid>/delete", methods=["POST"])
@admin_required
def delete_tag(tid):
    svc.delete_tag(tid)
    return done("Tag deleted.", "admin.tags")


# ---- subscriptions
@bp.route("/subscriptions")
@admin_required
def subscriptions():
    return render_template("admin_subs.html", subs=svc.subscriptions())


@bp.route("/subscriptions/add", methods=["POST"])
@admin_required
def add_subscription():
    f = request.form
    svc.add_subscription(V.required(f.get("plan_name"), "Plan name", 50), V.price(f.get("monthly_price")))
    return done("Plan added.", "admin.subscriptions")


@bp.route("/subscriptions/<int:sid>/update", methods=["POST"])
@admin_required
def update_subscription(sid):
    f = request.form
    svc.update_subscription(sid, V.required(f.get("plan_name"), "Plan name", 50), V.price(f.get("monthly_price")))
    return done("Plan updated.", "admin.subscriptions")


@bp.route("/subscriptions/<int:sid>/delete", methods=["POST"])
@admin_required
def delete_subscription(sid):
    svc.delete_subscription(sid)
    return done("Plan deleted.", "admin.subscriptions")


# ---- accounts + reports
@bp.route("/accounts")
@admin_required
def accounts():
    return render_template("admin_accounts.html", accounts=svc.list_accounts())


@bp.route("/accounts/<int:aid>/delete", methods=["POST"])
@admin_required
def delete_account(aid):
    svc.delete_account(aid)
    return done("Account deleted with all its profiles and activity.", "admin.accounts")


@bp.route("/reports")
@admin_required
def reports():
    min_ratings = max(request.args.get("min", 3, type=int), 1)
    return render_template("admin_reports.html", popular=svc.report_popularity(),
                           top=svc.report_top_rated(min_ratings), min_ratings=min_ratings)
