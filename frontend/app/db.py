"""Single gateway to the database. Everything else calls call_proc()/rows()/one().
No SQL strings live anywhere else in the app."""
import config


class AppError(Exception):
    """A message that is safe to show to the user."""


_pool = None


def _get_pool():
    global _pool
    if _pool is None:
        from mysql.connector import pooling
        _pool = pooling.MySQLConnectionPool(pool_name="cinelog", pool_size=5, **config.DB)
    return _pool


def friendly(e):
    errno = getattr(e, "errno", None)
    if errno == 1644:                      # SIGNAL SQLSTATE '45000' from a trigger/procedure
        return getattr(e, "msg", None) or "That action isn't allowed."
    if errno == 1062:
        return "That value already exists. Pick a different one."
    if errno in (1451, 1217):
        return "This can't be deleted because other records depend on it."
    if errno in (1452, 1216):
        return "A related record doesn't exist."
    if errno in (1048, 1364):
        return "A required field is missing."
    if errno in (3819, 4025):
        return "A value is outside the allowed range."
    if errno in (2003, 2002, 1045, 1049):
        return "Can't reach the database. Check the connection settings."
    return "The database rejected that request."


def call_proc(name, *args):
    """Call a stored procedure; returns a list of result sets (each a list of dicts)."""
    if config.USE_MOCK:
        from . import mock_db
        return mock_db.dispatch(name, args)
    import mysql.connector
    try:
        conn = _get_pool().get_connection()
    except mysql.connector.Error as e:
        raise AppError(friendly(e)) from e
    try:
        cur = conn.cursor(dictionary=True)
        cur.callproc(name, args)
        results = [r.fetchall() for r in cur.stored_results()]
        conn.commit()
        cur.close()
        return results
    except mysql.connector.Error as e:
        print("DB ERROR:", e.errno, e.msg)
        conn.rollback()
        raise AppError(friendly(e)) from e
    finally:
        conn.close()


def rows(name, *args):
    r = call_proc(name, *args)
    return r[0] if r else []


def one(name, *args):
    r = rows(name, *args)
    return r[0] if r else None
