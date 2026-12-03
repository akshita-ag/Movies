from datetime import datetime

from .db import AppError


def required(v, label, max_len=100):
    v = (v or "").strip()
    if not v:
        raise AppError(f"{label} is required.")
    if len(v) > max_len:
        raise AppError(f"{label} must be at most {max_len} characters.")
    return v


def email(v):
    v = required(v, "Email", 255)
    if "@" not in v or "." not in v.split("@")[-1]:
        raise AppError("Enter a valid email address.")
    return v


def password(v):
    if not v or len(v) < 6:
        raise AppError("Password must be at least 6 characters.")
    return v


def score(v):
    try:
        s = float(v)
    except (TypeError, ValueError):
        raise AppError("Pick a rating between 0.5 and 5.")
    if not 0.5 <= s <= 5 or (s * 2) % 1:
        raise AppError("Rating must be 0.5 to 5 in steps of 0.5.")
    return s


def percent(v):
    try:
        p = int(v)
    except (TypeError, ValueError):
        raise AppError("Completion must be a whole number from 0 to 100.")
    if not 0 <= p <= 100:
        raise AppError("Completion must be between 0 and 100.")
    return p


def price(v):
    try:
        p = round(float(v), 2)
    except (TypeError, ValueError):
        raise AppError("Price must be a number.")
    if p < 0:
        raise AppError("Price can't be negative.")
    return p


def date_str(v, label):
    try:
        d = datetime.strptime((v or "").strip(), "%Y-%m-%d").date()
    except ValueError:
        raise AppError(f"{label} must be a date like 1990-04-25.")
    if d > datetime.now().date():
        raise AppError(f"{label} can't be in the future.")
    return d.isoformat()


def int_id(v, label="Selection"):
    try:
        return int(v)
    except (TypeError, ValueError):
        raise AppError(f"{label} is invalid.")


def id_csv(values, label, min_items=0):
    ids = [str(int_id(x, label)) for x in values]
    if len(ids) < min_items:
        raise AppError(f"Pick at least {min_items} {label.lower()}.")
    return ",".join(ids)
