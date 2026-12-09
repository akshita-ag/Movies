-- Cinelog triggers. Run AFTER create.sql and procedures.sql, in the same schema (add your own USE line).
-- Safe to re-run: tables use IF NOT EXISTS, triggers are dropped first.
--
--   1. trg_profile_max4_bi         BEFORE INSERT ON profile   max 4 profiles per account
--   2. trg_rating_au_history       AFTER UPDATE ON rating     records every score change in rating_history
--      trg_rating_ad_history       AFTER DELETE ON rating     records removed ratings in rating_history
--   3. trg_*_audit_ad              AFTER DELETE ON account / movie / person   writes audit_log
--
-- MySQL does NOT fire triggers for rows removed by a foreign-key ON DELETE CASCADE. Deleting a profile,
-- account or movie therefore removes its ratings WITHOUT writing rating_history rows (the account/movie
-- deletion itself is still logged by trigger 3).

-- ------------------------------------------------------------------ cleanup of the earlier movie_stats design
DROP TRIGGER   IF EXISTS trg_rating_ai_stats;
DROP TRIGGER   IF EXISTS trg_rating_au_stats;
DROP TRIGGER   IF EXISTS trg_rating_ad_stats;
DROP PROCEDURE IF EXISTS sp_refresh_movie_stat;
DROP PROCEDURE IF EXISTS sp_refresh_movie_stats;
DROP TABLE     IF EXISTS movie_stats;

-- ------------------------------------------------------------------ tables
CREATE TABLE IF NOT EXISTS rating_history (
    history_id INT AUTO_INCREMENT PRIMARY KEY,
    account_id INT          NOT NULL,
    profile_id INT          NOT NULL,
    movie_id   INT          NOT NULL,
    action     VARCHAR(16)  NOT NULL,            -- 'CHANGED' or 'REMOVED'
    old_score  DECIMAL(2, 1) NOT NULL,
    new_score  DECIMAL(2, 1) NULL,               -- NULL when the rating was removed
    changed_at DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    INDEX rating_history_profile_ix (account_id, profile_id, movie_id)
    -- no foreign keys on purpose: the history must survive deletion of the profile or movie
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

-- ------------------------------------------------------------------ 2. rating history
-- sp_rate_movie uses INSERT ... ON DUPLICATE KEY UPDATE, so re-rating fires this UPDATE trigger.
-- Only real score changes are logged; re-submitting the same score is ignored.
DROP TRIGGER IF EXISTS trg_rating_au_history //
CREATE TRIGGER trg_rating_au_history AFTER UPDATE ON rating
FOR EACH ROW
BEGIN
    IF NOT (OLD.score <=> NEW.score) THEN
        INSERT INTO rating_history (account_id, profile_id, movie_id, action, old_score, new_score)
        VALUES (OLD.account_id, OLD.profile_id, OLD.movie_id, 'CHANGED', OLD.score, NEW.score);
    END IF;
END //

DROP TRIGGER IF EXISTS trg_rating_ad_history //
CREATE TRIGGER trg_rating_ad_history AFTER DELETE ON rating
FOR EACH ROW
BEGIN
    INSERT INTO rating_history (account_id, profile_id, movie_id, action, old_score, new_score)
    VALUES (OLD.account_id, OLD.profile_id, OLD.movie_id, 'REMOVED', OLD.score, NULL);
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

-- Try it:
--   CALL sp_rate_movie(1, 1, 3.0);  CALL sp_rate_movie(1, 1, 4.5);   SELECT * FROM rating_history;   -- CHANGED 3.0 -> 4.5
--   CALL sp_delete_rating(1, 1);                                     SELECT * FROM rating_history;   -- REMOVED 4.5
--   DELETE FROM person WHERE person_id = <unlinked id>;              SELECT * FROM audit_log;
--   5th profile for one account  ->  error 1644 'An account can have at most 4 profiles.'
