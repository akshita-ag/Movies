CREATE TABLE IF NOT EXISTS inactive_account_report (
    account_id    INT          NOT NULL PRIMARY KEY,
    username      VARCHAR(64)  NOT NULL,
    email         VARCHAR(128) NOT NULL,
    plan_name     VARCHAR(64)  NOT NULL,
    monthly_price DECIMAL(6, 2) NOT NULL,
    last_watch    DATETIME     NULL,          
    days_inactive INT          NULL,          
    flagged_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS popularity_snapshot (
    snapshot_date DATE         NOT NULL,
    rank_no       INT          NOT NULL,
    movie_id      INT          NOT NULL,
    title         VARCHAR(256) NOT NULL,
    viewers       INT          NOT NULL,
    total_watches INT          NOT NULL,
    PRIMARY KEY (snapshot_date, rank_no)
);

DELIMITER //

DROP EVENT IF EXISTS ev_refresh_movie_stats //

DROP EVENT IF EXISTS ev_purge_audit_log //
CREATE EVENT ev_purge_audit_log
ON SCHEDULE EVERY 1 WEEK STARTS (TIMESTAMP(CURRENT_DATE) + INTERVAL 1 DAY + INTERVAL 4 HOUR)
DO
BEGIN
    DELETE FROM audit_log WHERE logged_at < NOW() - INTERVAL 90 DAY;
END //

DROP EVENT IF EXISTS ev_popularity_snapshot //
CREATE EVENT ev_popularity_snapshot
ON SCHEDULE EVERY 1 DAY STARTS (TIMESTAMP(CURRENT_DATE) + INTERVAL 1 DAY + INTERVAL 3 HOUR + INTERVAL 30 MINUTE)
DO
BEGIN
    DELETE FROM popularity_snapshot WHERE snapshot_date = CURRENT_DATE;      -- re-runnable on the same day
    INSERT INTO popularity_snapshot (snapshot_date, rank_no, movie_id, title, viewers, total_watches)
    SELECT CURRENT_DATE, ROW_NUMBER() OVER (ORDER BY SUM(w.watch_count) DESC, COUNT(*) DESC, m.movie_id),
           m.movie_id, m.title, COUNT(*), SUM(w.watch_count)
    FROM watch_history w JOIN movie m ON m.movie_id = w.movie_id
    GROUP BY m.movie_id, m.title
    ORDER BY SUM(w.watch_count) DESC, COUNT(*) DESC, m.movie_id
    LIMIT 10;
END //


DROP EVENT IF EXISTS ev_flag_inactive_accounts //
CREATE EVENT ev_flag_inactive_accounts
ON SCHEDULE EVERY 1 WEEK STARTS (TIMESTAMP(CURRENT_DATE) + INTERVAL 1 DAY + INTERVAL 5 HOUR)
DO
BEGIN
    DELETE FROM inactive_account_report;
    INSERT INTO inactive_account_report (account_id, username, email, plan_name, monthly_price, last_watch, days_inactive)
    SELECT a.account_id, a.username, a.email, s.plan_name, s.monthly_price,
           MAX(w.watch_date), DATEDIFF(NOW(), MAX(w.watch_date))
    FROM account a
    JOIN subscription s ON s.subscription_id = a.subscription_id
    LEFT JOIN watch_history w ON w.account_id = a.account_id
    WHERE a.role <> 'admin'
    GROUP BY a.account_id, a.username, a.email, s.plan_name, s.monthly_price
    HAVING MAX(w.watch_date) IS NULL OR MAX(w.watch_date) < NOW() - INTERVAL 90 DAY;
END //

DELIMITER ;
