from flask import Flask, flash, redirect, render_template, request

import config
from .db import AppError


def create_app():
    app = Flask(__name__)
    app.config["SECRET_KEY"] = config.SECRET_KEY

    from .routes import auth, user, admin
    app.register_blueprint(auth.bp)
    app.register_blueprint(user.bp)
    app.register_blueprint(admin.bp)

    @app.errorhandler(AppError)
    def handle_app_error(e):
        # Validation and DB errors become readable messages, never stack traces.
        if request.method == "POST":
            flash(str(e), "error")
            return redirect(request.referrer or "/")
        return render_template("error.html", message=str(e)), 400

    @app.errorhandler(404)
    def not_found(_):
        return render_template("error.html", message="That page doesn't exist."), 404

    @app.errorhandler(500)
    def server_error(_):
        return render_template("error.html", message="Something went wrong on our side. Try again."), 500

    return app
