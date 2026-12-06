from functools import wraps

from flask import Blueprint, flash, redirect, render_template, request, session, url_for
from werkzeug.security import check_password_hash, generate_password_hash

from .. import services as svc
from .. import validators as V
from ..db import AppError

bp = Blueprint("auth", __name__)


def login_required(f):
    @wraps(f)
    def wrapper(*a, **kw):
        if "account_id" not in session:
            flash("Log in to continue.", "error")
            return redirect(url_for("auth.login"))
        return f(*a, **kw)
    return wrapper


def profile_required(f):
    @wraps(f)
    @login_required
    def wrapper(*a, **kw):
        if "profile_id" not in session:
            flash("Choose a profile first.", "error")
            return redirect(url_for("user.profiles"))
        return f(*a, **kw)
    return wrapper


def admin_required(f):
    @wraps(f)
    @login_required
    def wrapper(*a, **kw):
        if session.get("role") != "admin":
            flash("Admins only.", "error")
            return redirect(url_for("user.home"))
        return f(*a, **kw)
    return wrapper


@bp.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        username = V.required(request.form.get("username"), "Username", 50)
        acct = svc.get_login(username)
        if not acct:
            raise AppError("Wrong username or password.")
        # Real schema names the column `password`; the mock contract says `password_hash`. Accept either.
        stored = acct.get("password_hash") or acct.get("password") or ""
        if not check_password_hash(stored, request.form.get("password", "")):
            raise AppError("Wrong username or password.")
        session.clear()
        # The real account table has no role column: default to a normal user.
        session.update(account_id=acct["account_id"], username=acct["username"], role=acct.get("role", "user"))
        return redirect(url_for("user.home"))
    return render_template("login.html")


@bp.route("/register", methods=["GET", "POST"])
def register():
    if request.method == "POST":
        f = request.form
        svc.register(V.required(f.get("username"), "Username", 50), V.email(f.get("email")),
                     generate_password_hash(V.password(f.get("password"))),
                     V.int_id(f.get("subscription_id"), "Plan"))
        flash("Account created. Log in to continue.")
        return redirect(url_for("auth.login"))
    return render_template("register.html", subscriptions=svc.subscriptions())


@bp.route("/logout", methods=["POST"])
def logout():
    session.clear()
    return redirect(url_for("auth.login"))
