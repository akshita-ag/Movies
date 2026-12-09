-- Cinelog triggers. Run AFTER create.sql and procedures.sql, in the same schema (add your own USE line).
-- Safe to re-run: tables use IF NOT EXISTS, triggers and the helper procedure are dropped first.
--
--   1. trg_profile_max4_bi      BEFORE INSERT ON profile   max 4 profiles per account
--   2. trg_rating_*_stats       AFTER INSERT/UPDATE/DELETE ON rating   keeps movie_stats in sync
--   3. trg_*_audit_ad           AFTER DELETE ON account / movie / person   writes audit_log
--
-- MySQL does NOT fire triggers for rows removed by a foreign-key ON DELETE CASCADE. So when a profile,
-- account or movie is deleted and its ratings cascade away, trg_rating_ad_stats does not run.
--   * movie_stats rows of a deleted movie go away through the FK below (ON DELETE CASCADE).
--   * after deleting a profile or account, call sp_refresh_movie_stats() (or call it from those procedures).

-- ------------------------------------------------------------------ tables
CREATE TABLE IF NOT EXISTS movie_stats (
    movie_id     INT PRIMARY KEY,
    rating_count INT NOT NULL DEFAULT 0,
    avg_score    DECIMAL(3, 2) NULL,
    CONSTRAINT movie_stats_movie_fk FOREIGN KEY (movie_id)
        REFERENCES movie(movie_id) ON UPDATE CASCADE ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS audit_log (
    audit_id   INT AUTO_INCREMENT PRIMARY KEY,
    table_name VARCHAR(32)  NOT NULL,
    row_id     INT          NOT NULL,
    row_label  VARCHAR(255) NULL,          -- username / title / person name at the time of deletion
    action     VARCHAR(16)  NOT NULL DEFAULT 'DELETE',
    db_user    VARCHAR(128) NOT NULL DEFAULT (CURRENT_USER()),
    logged_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP
);

DELIMITER //

-- ------------------------------------------------------------------ 1. max 4 profiles
DROP TRIGGER IF EXISTS trg_profile_max4_bi //
CREATE TRIGGER trg_profile_max4_bi BEFORE INSERT ON profile
FOR EACH ROW
BEGIN
    IF (SELECT COUNT(*) FROM profile WHERE account_id = NEW.account_id) >= 4 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'An account can have at most 4 profiles.';
    END IF;
END //

-- ------------------------------------------------------------------ 2. rating summary
-- Recomputes one movie's row from rating. Also used by the triggers below.
DROP PROCEDURE IF EXISTS sp_refresh_movie_stat //
CREATE PROCEDURE sp_refresh_movie_stat(IN p_movie_id INT)
BEGIN
    IF EXISTS (SELECT 1 FROM movie WHERE movie_id = p_movie_id) THEN
        INSERT INTO movie_stats (movie_id, rating_count, avg_score)
        SELECT p_movie_id, COUNT(*), ROUND(AVG(score), 2) FROM rating WHERE movie_id = p_movie_id
        ON DUPLICATE KEY UPDATE rating_count = VALUES(rating_count), avg_score = VALUES(avg_score);
    END IF;
END //

-- Full rebuild: use for the first backfill and after deleting a profile or account.
DROP PROCEDURE IF EXISTS sp_refresh_movie_stats //
CREATE PROCEDURE sp_refresh_movie_stats()
BEGIN
    DELETE FROM movie_stats;
    INSERT INTO movie_stats (movie_id, rating_count, avg_score)
    SELECT movie_id, COUNT(*), ROUND(AVG(score), 2) FROM rating GROUP BY movie_id;
END //

DROP TRIGGER IF EXISTS trg_rating_ai_stats //
CREATE TRIGGER trg_rating_ai_stats AFTER INSERT ON rating
FOR EACH ROW
BEGIN
    CALL sp_refresh_movie_stat(NEW.movie_id);
END //

DROP TRIGGER IF EXISTS trg_rating_au_stats //
CREATE TRIGGER trg_rating_au_stats AFTER UPDATE ON rating
FOR EACH ROW
BEGIN
    CALL sp_refresh_movie_stat(NEW.movie_id);
    IF OLD.movie_id <> NEW.movie_id THEN
        CALL sp_refresh_movie_stat(OLD.movie_id);
    END IF;
END //

DROP TRIGGER IF EXISTS trg_rating_ad_stats //
CREATE TRIGGER trg_rating_ad_stats AFTER DELETE ON rating
FOR EACH ROW
BEGIN
    CALL sp_refresh_movie_stat(OLD.movie_id);
END //

-- ------------------------------------------------------------------ 3. audit log on deletes
DROP TRIGGER IF EXISTS trg_account_audit_ad //
CREATE TRIGGER trg_account_audit_ad AFTER DELETE ON account
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_id, row_label) VALUES ('account', OLD.account_id, OLD.username);
END //

DROP TRIGGER IF EXISTS trg_movie_audit_ad //
CREATE TRIGGER trg_movie_audit_ad AFTER DELETE ON movie
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_id, row_label) VALUES ('movie', OLD.movie_id, OLD.title);
END //

DROP TRIGGER IF EXISTS trg_person_audit_ad //
CREATE TRIGGER trg_person_audit_ad AFTER DELETE ON person
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_id, row_label) VALUES ('person', OLD.person_id, OLD.name);
END //

DELIMITER ;

-- ------------------------------------------------------------------ backfill existing ratings
CALL sp_refresh_movie_stats();

-- Try it:
--   SELECT * FROM movie_stats WHERE movie_id = 1;
--   CALL sp_rate_movie(1, 1, 4.5);   SELECT * FROM movie_stats WHERE movie_id = 1;
--   DELETE FROM person WHERE person_id = <unlinked id>;   SELECT * FROM audit_log;
--   INSERT a 5th profile for one account  ->  error 1644 'An account can have at most 4 profiles.'
