-- Cinelog: schema tweaks, view, triggers and stored procedures for the Flask front end.
-- Contract: frontend/PROCEDURES.md.  Target: MySQL 8.0+.
--
-- ASSUMED COLUMN NAMES (adjust here if your dump differs):
--   subscription(subscription_id, plan_name, monthly_price)   genre(genre_id, genre_name)   tag(tag_id, tag_text)
--   movie(movie_id, title)     person(person_id, name, dob, nationality, is_actor, is_director, is_producer)
--   account(account_id, username, email, password, subscription_id)
--   profile(account_id, profile_id, profile_name)
--   movie_genre(movie_id, genre_id)  movie_tag(movie_id, tag_id)  movie_person(movie_id, person_id)
--   profile_genre(account_id, profile_id, genre_id)  profile_tag(account_id, profile_id, tag_id)
--   rating(rating_id, account_id, profile_id, movie_id, score, rating_date)
--   watch_history(watch_id, account_id, profile_id, movie_id, watch_date, completion_percent, watch_count)
-- Primary keys are NOT auto-increment in the dump, so new ids are MAX(id)+1.
--
-- Run once. The ALTERs are not re-runnable (they error if already applied); comment them out on a second run.

USE movie_db;   -- change to your schema name

-- ------------------------------------------------------------------ schema changes
ALTER TABLE account ADD COLUMN role VARCHAR(10) NOT NULL DEFAULT 'user';
ALTER TABLE account MODIFY COLUMN password VARCHAR(255) NOT NULL;     -- werkzeug hashes are ~100+ chars
ALTER TABLE movie   ADD CONSTRAINT uq_movie_title UNIQUE (title);
-- Make the first account an admin (change the username), then give it a werkzeug hash for the password:
--   python -c "from werkzeug.security import generate_password_hash as g; print(g('admin123'))"
-- UPDATE account SET role='admin', password='<hash>' WHERE username='<your admin>';
-- Seeded accounts also need werkzeug hashes, or nobody can log in.

DROP VIEW IF EXISTS v_movie_card;
CREATE VIEW v_movie_card AS
SELECT m.movie_id, m.title,
       (SELECT GROUP_CONCAT(g.genre_name ORDER BY g.genre_name SEPARATOR ', ')
          FROM movie_genre mg JOIN genre g ON g.genre_id = mg.genre_id WHERE mg.movie_id = m.movie_id) AS genres,
       (SELECT ROUND(AVG(r.score), 2) FROM rating r WHERE r.movie_id = m.movie_id) AS avg_score,
       (SELECT COUNT(*) FROM rating r WHERE r.movie_id = m.movie_id) AS rating_count
FROM movie m;

DELIMITER $$

-- ------------------------------------------------------------------ triggers
DROP TRIGGER IF EXISTS trg_profile_bi$$
CREATE TRIGGER trg_profile_bi BEFORE INSERT ON profile FOR EACH ROW
BEGIN
  IF (SELECT COUNT(*) FROM profile WHERE account_id = NEW.account_id) >= 4 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'An account can have at most 4 profiles.';
  END IF;
  IF EXISTS (SELECT 1 FROM profile WHERE account_id = NEW.account_id AND LOWER(profile_name) = LOWER(NEW.profile_name)) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You already have a profile with that name.';
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_profile_bu$$
CREATE TRIGGER trg_profile_bu BEFORE UPDATE ON profile FOR EACH ROW
BEGIN
  IF EXISTS (SELECT 1 FROM profile WHERE account_id = NEW.account_id AND profile_id <> NEW.profile_id
             AND LOWER(profile_name) = LOWER(NEW.profile_name)) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You already have a profile with that name.';
  END IF;
END$$

-- ------------------------------------------------------------------ lookups
DROP PROCEDURE IF EXISTS sp_get_login$$
CREATE PROCEDURE sp_get_login(IN p_username VARCHAR(50))
  SELECT account_id, username, password AS password_hash, role FROM account WHERE LOWER(username) = LOWER(p_username)$$

DROP PROCEDURE IF EXISTS sp_list_subscriptions$$
CREATE PROCEDURE sp_list_subscriptions()
  SELECT subscription_id, plan_name, monthly_price FROM subscription ORDER BY monthly_price$$

DROP PROCEDURE IF EXISTS sp_list_genres$$
CREATE PROCEDURE sp_list_genres() SELECT genre_id, genre_name FROM genre ORDER BY genre_name$$

DROP PROCEDURE IF EXISTS sp_list_tags$$
CREATE PROCEDURE sp_list_tags() SELECT tag_id, tag_text FROM tag ORDER BY tag_text$$

-- ------------------------------------------------------------------ accounts / profiles
DROP PROCEDURE IF EXISTS sp_register_account$$
CREATE PROCEDURE sp_register_account(IN p_username VARCHAR(50), IN p_email VARCHAR(255),
                                     IN p_hash VARCHAR(255), IN p_sub INT)
BEGIN
  DECLARE v_id INT;
  IF EXISTS (SELECT 1 FROM account WHERE LOWER(username) = LOWER(p_username)) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That username is taken.';
  END IF;
  IF EXISTS (SELECT 1 FROM account WHERE LOWER(email) = LOWER(p_email)) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That email is already registered.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM subscription WHERE subscription_id = p_sub) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Choose a valid plan.';
  END IF;
  SELECT COALESCE(MAX(account_id), 0) + 1 INTO v_id FROM account;
  INSERT INTO account (account_id, username, email, password, subscription_id, role)
    VALUES (v_id, p_username, p_email, p_hash, p_sub, 'user');
  INSERT INTO profile (account_id, profile_id, profile_name) VALUES (v_id, 1, p_username);   -- min. 1 profile
END$$

DROP PROCEDURE IF EXISTS sp_list_profiles$$
CREATE PROCEDURE sp_list_profiles(IN p_account INT)
  SELECT profile_id, profile_name FROM profile WHERE account_id = p_account ORDER BY profile_id$$

DROP PROCEDURE IF EXISTS sp_create_profile$$
CREATE PROCEDURE sp_create_profile(IN p_account INT, IN p_name VARCHAR(50))
BEGIN
  DECLARE v_pid INT;
  -- lowest free id in 1..4 (the trigger enforces the max of 4 and unique names)
  SELECT MIN(n) INTO v_pid FROM (SELECT 1 n UNION SELECT 2 UNION SELECT 3 UNION SELECT 4) x
   WHERE n NOT IN (SELECT profile_id FROM profile WHERE account_id = p_account);
  IF v_pid IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'An account can have at most 4 profiles.';
  END IF;
  INSERT INTO profile (account_id, profile_id, profile_name) VALUES (p_account, v_pid, p_name);
END$$

DROP PROCEDURE IF EXISTS sp_rename_profile$$
CREATE PROCEDURE sp_rename_profile(IN p_account INT, IN p_pid INT, IN p_name VARCHAR(50))
BEGIN
  IF NOT EXISTS (SELECT 1 FROM profile WHERE account_id = p_account AND profile_id = p_pid) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That profile isn''t on your account.';
  END IF;
  UPDATE profile SET profile_name = p_name WHERE account_id = p_account AND profile_id = p_pid;
END$$

DROP PROCEDURE IF EXISTS sp_delete_profile$$
CREATE PROCEDURE sp_delete_profile(IN p_account INT, IN p_pid INT)
BEGIN
  IF NOT EXISTS (SELECT 1 FROM profile WHERE account_id = p_account AND profile_id = p_pid) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That profile isn''t on your account.';
  END IF;
  IF (SELECT COUNT(*) FROM profile WHERE account_id = p_account) <= 1 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'An account must keep at least one profile.';
  END IF;
  DELETE FROM rating        WHERE account_id = p_account AND profile_id = p_pid;
  DELETE FROM watch_history WHERE account_id = p_account AND profile_id = p_pid;
  DELETE FROM profile_genre WHERE account_id = p_account AND profile_id = p_pid;
  DELETE FROM profile_tag   WHERE account_id = p_account AND profile_id = p_pid;
  DELETE FROM profile       WHERE account_id = p_account AND profile_id = p_pid;
END$$

-- ------------------------------------------------------------------ movies
DROP PROCEDURE IF EXISTS sp_search_movies$$
CREATE PROCEDURE sp_search_movies(IN p_q VARCHAR(255), IN p_genre INT, IN p_limit INT, IN p_offset INT)
BEGIN
  SELECT c.* FROM v_movie_card c
   WHERE (p_q IS NULL OR p_q = '' OR c.title LIKE CONCAT('%', p_q, '%'))
     AND (p_genre IS NULL OR p_genre = 0
          OR EXISTS (SELECT 1 FROM movie_genre mg WHERE mg.movie_id = c.movie_id AND mg.genre_id = p_genre))
   ORDER BY c.title LIMIT p_limit OFFSET p_offset;
  SELECT COUNT(*) AS total FROM v_movie_card c
   WHERE (p_q IS NULL OR p_q = '' OR c.title LIKE CONCAT('%', p_q, '%'))
     AND (p_genre IS NULL OR p_genre = 0
          OR EXISTS (SELECT 1 FROM movie_genre mg WHERE mg.movie_id = c.movie_id AND mg.genre_id = p_genre));
END$$

DROP PROCEDURE IF EXISTS sp_get_movie$$
CREATE PROCEDURE sp_get_movie(IN p_movie INT, IN p_account INT, IN p_pid INT)
BEGIN
  SELECT * FROM v_movie_card WHERE movie_id = p_movie;                                              -- 1
  SELECT g.genre_id, g.genre_name FROM movie_genre mg JOIN genre g ON g.genre_id = mg.genre_id
   WHERE mg.movie_id = p_movie ORDER BY g.genre_name;                                               -- 2
  SELECT t.tag_id, t.tag_text FROM movie_tag mt JOIN tag t ON t.tag_id = mt.tag_id
   WHERE mt.movie_id = p_movie ORDER BY t.tag_text;                                                 -- 3
  SELECT p.name,
         CONCAT_WS(', ', IF(p.is_actor, 'Actor', NULL), IF(p.is_director, 'Director', NULL),
                         IF(p.is_producer, 'Producer', NULL)) AS roles
    FROM movie_person mp JOIN person p ON p.person_id = mp.person_id
   WHERE mp.movie_id = p_movie ORDER BY p.name;                                                     -- 4
  SELECT score, rating_date FROM rating
   WHERE movie_id = p_movie AND account_id = p_account AND profile_id = p_pid;                      -- 5
  SELECT watch_date, completion_percent, watch_count FROM watch_history
   WHERE movie_id = p_movie AND account_id = p_account AND profile_id = p_pid;                      -- 6
END$$

-- ------------------------------------------------------------------ ratings / watch / favourites
DROP PROCEDURE IF EXISTS sp_rate_movie$$
CREATE PROCEDURE sp_rate_movie(IN p_account INT, IN p_pid INT, IN p_movie INT, IN p_score DECIMAL(2,1))
BEGIN
  DECLARE v_id INT;
  IF NOT EXISTS (SELECT 1 FROM profile WHERE account_id = p_account AND profile_id = p_pid) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That profile isn''t on your account.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM movie WHERE movie_id = p_movie) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That movie doesn''t exist.';
  END IF;
  IF p_score < 0.5 OR p_score > 5 OR MOD(p_score * 2, 1) <> 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Rating must be 0.5 to 5 in steps of 0.5.';
  END IF;
  SELECT rating_id INTO v_id FROM rating WHERE account_id = p_account AND profile_id = p_pid AND movie_id = p_movie;
  IF v_id IS NULL THEN
    SELECT COALESCE(MAX(rating_id), 0) + 1 INTO v_id FROM rating;
    INSERT INTO rating (rating_id, account_id, profile_id, movie_id, score, rating_date)
      VALUES (v_id, p_account, p_pid, p_movie, p_score, NOW());
  ELSE
    UPDATE rating SET score = p_score, rating_date = NOW() WHERE rating_id = v_id;
  END IF;
END$$

DROP PROCEDURE IF EXISTS sp_delete_rating$$
CREATE PROCEDURE sp_delete_rating(IN p_account INT, IN p_pid INT, IN p_movie INT)
  DELETE FROM rating WHERE account_id = p_account AND profile_id = p_pid AND movie_id = p_movie$$

DROP PROCEDURE IF EXISTS sp_my_ratings$$
CREATE PROCEDURE sp_my_ratings(IN p_account INT, IN p_pid INT)
  SELECT r.movie_id, m.title, r.score, r.rating_date FROM rating r JOIN movie m ON m.movie_id = r.movie_id
   WHERE r.account_id = p_account AND r.profile_id = p_pid ORDER BY r.rating_date DESC$$

DROP PROCEDURE IF EXISTS sp_record_watch$$
CREATE PROCEDURE sp_record_watch(IN p_account INT, IN p_pid INT, IN p_movie INT, IN p_pct INT)
BEGIN
  DECLARE v_id INT;
  IF NOT EXISTS (SELECT 1 FROM profile WHERE account_id = p_account AND profile_id = p_pid) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That profile isn''t on your account.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM movie WHERE movie_id = p_movie) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That movie doesn''t exist.';
  END IF;
  IF p_pct < 0 OR p_pct > 100 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Completion must be between 0 and 100.';
  END IF;
  SELECT watch_id INTO v_id FROM watch_history WHERE account_id = p_account AND profile_id = p_pid AND movie_id = p_movie;
  IF v_id IS NULL THEN
    SELECT COALESCE(MAX(watch_id), 0) + 1 INTO v_id FROM watch_history;
    INSERT INTO watch_history (watch_id, account_id, profile_id, movie_id, watch_date, completion_percent, watch_count)
      VALUES (v_id, p_account, p_pid, p_movie, NOW(), p_pct, 1);
  ELSE
    UPDATE watch_history SET watch_count = watch_count + 1, completion_percent = p_pct, watch_date = NOW()
     WHERE watch_id = v_id;
  END IF;
END$$

DROP PROCEDURE IF EXISTS sp_get_history$$
CREATE PROCEDURE sp_get_history(IN p_account INT, IN p_pid INT)
  SELECT w.movie_id, m.title, w.watch_date, w.completion_percent, w.watch_count
    FROM watch_history w JOIN movie m ON m.movie_id = w.movie_id
   WHERE w.account_id = p_account AND w.profile_id = p_pid ORDER BY w.watch_date DESC$$

DROP PROCEDURE IF EXISTS sp_delete_watch$$
CREATE PROCEDURE sp_delete_watch(IN p_account INT, IN p_pid INT, IN p_movie INT)
  DELETE FROM watch_history WHERE account_id = p_account AND profile_id = p_pid AND movie_id = p_movie$$

DROP PROCEDURE IF EXISTS sp_get_favourites$$
CREATE PROCEDURE sp_get_favourites(IN p_account INT, IN p_pid INT)
BEGIN
  SELECT genre_id FROM profile_genre WHERE account_id = p_account AND profile_id = p_pid;
  SELECT tag_id   FROM profile_tag   WHERE account_id = p_account AND profile_id = p_pid;
END$$

DROP PROCEDURE IF EXISTS sp_set_favourites$$
CREATE PROCEDURE sp_set_favourites(IN p_account INT, IN p_pid INT, IN p_genres TEXT, IN p_tags TEXT)
BEGIN
  DELETE FROM profile_genre WHERE account_id = p_account AND profile_id = p_pid;
  DELETE FROM profile_tag   WHERE account_id = p_account AND profile_id = p_pid;
  IF p_genres IS NOT NULL AND p_genres <> '' THEN
    INSERT INTO profile_genre (account_id, profile_id, genre_id)
      SELECT p_account, p_pid, j.id FROM JSON_TABLE(CONCAT('[', p_genres, ']'), '$[*]' COLUMNS (id INT PATH '$')) j;
  END IF;
  IF p_tags IS NOT NULL AND p_tags <> '' THEN
    INSERT INTO profile_tag (account_id, profile_id, tag_id)
      SELECT p_account, p_pid, j.id FROM JSON_TABLE(CONCAT('[', p_tags, ']'), '$[*]' COLUMNS (id INT PATH '$')) j;
  END IF;
END$$

DROP PROCEDURE IF EXISTS sp_recommend$$
CREATE PROCEDURE sp_recommend(IN p_account INT, IN p_pid INT)
  SELECT c.* FROM v_movie_card c
   WHERE c.movie_id NOT IN (SELECT movie_id FROM watch_history WHERE account_id = p_account AND profile_id = p_pid)
   ORDER BY 2 * (SELECT COUNT(*) FROM movie_genre mg JOIN profile_genre pg
                  ON pg.genre_id = mg.genre_id AND pg.account_id = p_account AND pg.profile_id = p_pid
                 WHERE mg.movie_id = c.movie_id)
          + (SELECT COUNT(*) FROM movie_tag mt JOIN profile_tag pt
                  ON pt.tag_id = mt.tag_id AND pt.account_id = p_account AND pt.profile_id = p_pid
                 WHERE mt.movie_id = c.movie_id) DESC,
            COALESCE(c.avg_score, 0) DESC
   LIMIT 12$$

-- ------------------------------------------------------------------ admin: movies
-- Replaces a movie's genres from a CSV; needs >= 1 valid genre.
DROP PROCEDURE IF EXISTS sp_set_movie_genres$$
CREATE PROCEDURE sp_set_movie_genres(IN p_movie INT, IN p_genres TEXT)
BEGIN
  IF p_genres IS NULL OR p_genres = '' OR EXISTS (
       SELECT 1 FROM JSON_TABLE(CONCAT('[', p_genres, ']'), '$[*]' COLUMNS (id INT PATH '$')) j
        WHERE j.id NOT IN (SELECT genre_id FROM genre)) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A movie needs at least one valid genre.';
  END IF;
  DELETE FROM movie_genre WHERE movie_id = p_movie;
  INSERT INTO movie_genre (movie_id, genre_id)
    SELECT DISTINCT p_movie, j.id FROM JSON_TABLE(CONCAT('[', p_genres, ']'), '$[*]' COLUMNS (id INT PATH '$')) j;
END$$

DROP PROCEDURE IF EXISTS sp_add_movie$$
CREATE PROCEDURE sp_add_movie(IN p_title VARCHAR(255), IN p_genres TEXT)
BEGIN
  DECLARE v_id INT;
  IF EXISTS (SELECT 1 FROM movie WHERE LOWER(title) = LOWER(p_title)) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A movie with that title already exists.';
  END IF;
  IF p_genres IS NULL OR p_genres = '' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A movie needs at least one valid genre.';
  END IF;
  SELECT COALESCE(MAX(movie_id), 0) + 1 INTO v_id FROM movie;
  INSERT INTO movie (movie_id, title) VALUES (v_id, p_title);
  CALL sp_set_movie_genres(v_id, p_genres);     -- a failure here rolls back the whole call (app rolls back on error)
END$$

DROP PROCEDURE IF EXISTS sp_update_movie$$
CREATE PROCEDURE sp_update_movie(IN p_id INT, IN p_title VARCHAR(255), IN p_genres TEXT)
BEGIN
  IF NOT EXISTS (SELECT 1 FROM movie WHERE movie_id = p_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That movie doesn''t exist.';
  END IF;
  IF EXISTS (SELECT 1 FROM movie WHERE LOWER(title) = LOWER(p_title) AND movie_id <> p_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A movie with that title already exists.';
  END IF;
  UPDATE movie SET title = p_title WHERE movie_id = p_id;
  CALL sp_set_movie_genres(p_id, p_genres);
END$$

DROP PROCEDURE IF EXISTS sp_delete_movie$$
CREATE PROCEDURE sp_delete_movie(IN p_id INT)
BEGIN
  DELETE FROM rating        WHERE movie_id = p_id;
  DELETE FROM watch_history WHERE movie_id = p_id;
  DELETE FROM movie_genre   WHERE movie_id = p_id;
  DELETE FROM movie_tag     WHERE movie_id = p_id;
  DELETE FROM movie_person  WHERE movie_id = p_id;
  DELETE FROM movie         WHERE movie_id = p_id;
END$$

-- ------------------------------------------------------------------ admin: people
DROP PROCEDURE IF EXISTS sp_list_people$$
CREATE PROCEDURE sp_list_people()
  SELECT person_id, name, DATE_FORMAT(dob, '%Y-%m-%d') AS dob, nationality,
         CONCAT_WS(', ', IF(is_actor, 'Actor', NULL), IF(is_director, 'Director', NULL),
                         IF(is_producer, 'Producer', NULL)) AS roles_text
    FROM person ORDER BY name$$

DROP PROCEDURE IF EXISTS sp_add_person$$
CREATE PROCEDURE sp_add_person(IN p_name VARCHAR(100), IN p_dob DATE, IN p_nat VARCHAR(60), IN p_roles VARCHAR(100))
BEGIN
  DECLARE v_id INT;
  IF p_roles IS NULL OR p_roles = '' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A person needs at least one role.';
  END IF;
  SELECT COALESCE(MAX(person_id), 0) + 1 INTO v_id FROM person;
  INSERT INTO person (person_id, name, dob, nationality, is_actor, is_director, is_producer)
    VALUES (v_id, p_name, p_dob, p_nat,
            FIND_IN_SET('Actor', p_roles) > 0, FIND_IN_SET('Director', p_roles) > 0, FIND_IN_SET('Producer', p_roles) > 0);
END$$

DROP PROCEDURE IF EXISTS sp_update_person$$
CREATE PROCEDURE sp_update_person(IN p_id INT, IN p_name VARCHAR(100), IN p_dob DATE, IN p_nat VARCHAR(60),
                                  IN p_roles VARCHAR(100))
BEGIN
  IF NOT EXISTS (SELECT 1 FROM person WHERE person_id = p_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That person doesn''t exist.';
  END IF;
  IF p_roles IS NULL OR p_roles = '' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A person needs at least one role.';
  END IF;
  UPDATE person SET name = p_name, dob = p_dob, nationality = p_nat,
         is_actor = FIND_IN_SET('Actor', p_roles) > 0, is_director = FIND_IN_SET('Director', p_roles) > 0,
         is_producer = FIND_IN_SET('Producer', p_roles) > 0
   WHERE person_id = p_id;
END$$

-- movie_person has a RESTRICT foreign key, so a linked person raises error 1451, which the app already
-- maps to "This can't be deleted because other records depend on it."
DROP PROCEDURE IF EXISTS sp_delete_person$$
CREATE PROCEDURE sp_delete_person(IN p_id INT) DELETE FROM person WHERE person_id = p_id$$

-- ------------------------------------------------------------------ admin: tags / subscriptions
DROP PROCEDURE IF EXISTS sp_add_tag$$
CREATE PROCEDURE sp_add_tag(IN p_text VARCHAR(50))
BEGIN
  DECLARE v_id INT;
  IF EXISTS (SELECT 1 FROM tag WHERE LOWER(tag_text) = LOWER(p_text)) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That tag already exists.';
  END IF;
  SELECT COALESCE(MAX(tag_id), 0) + 1 INTO v_id FROM tag;
  INSERT INTO tag (tag_id, tag_text) VALUES (v_id, p_text);
END$$

DROP PROCEDURE IF EXISTS sp_update_tag$$
CREATE PROCEDURE sp_update_tag(IN p_id INT, IN p_text VARCHAR(50))
BEGIN
  IF EXISTS (SELECT 1 FROM tag WHERE LOWER(tag_text) = LOWER(p_text) AND tag_id <> p_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That tag already exists.';
  END IF;
  UPDATE tag SET tag_text = p_text WHERE tag_id = p_id;
END$$

DROP PROCEDURE IF EXISTS sp_delete_tag$$
CREATE PROCEDURE sp_delete_tag(IN p_id INT)
BEGIN
  DELETE FROM movie_tag   WHERE tag_id = p_id;
  DELETE FROM profile_tag WHERE tag_id = p_id;
  DELETE FROM tag         WHERE tag_id = p_id;
END$$

DROP PROCEDURE IF EXISTS sp_add_subscription$$
CREATE PROCEDURE sp_add_subscription(IN p_plan VARCHAR(50), IN p_price DECIMAL(6,2))
BEGIN
  DECLARE v_id INT;
  IF EXISTS (SELECT 1 FROM subscription WHERE LOWER(plan_name) = LOWER(p_plan)) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That plan already exists.';
  END IF;
  SELECT COALESCE(MAX(subscription_id), 0) + 1 INTO v_id FROM subscription;
  INSERT INTO subscription (subscription_id, plan_name, monthly_price) VALUES (v_id, p_plan, p_price);
END$$

DROP PROCEDURE IF EXISTS sp_update_subscription$$
CREATE PROCEDURE sp_update_subscription(IN p_id INT, IN p_plan VARCHAR(50), IN p_price DECIMAL(6,2))
BEGIN
  IF EXISTS (SELECT 1 FROM subscription WHERE LOWER(plan_name) = LOWER(p_plan) AND subscription_id <> p_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That plan already exists.';
  END IF;
  UPDATE subscription SET plan_name = p_plan, monthly_price = p_price WHERE subscription_id = p_id;
END$$

DROP PROCEDURE IF EXISTS sp_delete_subscription$$
CREATE PROCEDURE sp_delete_subscription(IN p_id INT)
BEGIN
  IF EXISTS (SELECT 1 FROM account WHERE subscription_id = p_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This plan is in use by accounts, so it can''t be deleted.';
  END IF;
  DELETE FROM subscription WHERE subscription_id = p_id;
END$$

-- ------------------------------------------------------------------ admin: accounts / reports
DROP PROCEDURE IF EXISTS sp_list_accounts$$
CREATE PROCEDURE sp_list_accounts()
  SELECT a.account_id, a.username, a.email, a.role, s.plan_name,
         (SELECT COUNT(*) FROM profile p WHERE p.account_id = a.account_id) AS profile_count
    FROM account a JOIN subscription s ON s.subscription_id = a.subscription_id ORDER BY a.account_id$$

DROP PROCEDURE IF EXISTS sp_delete_account$$
CREATE PROCEDURE sp_delete_account(IN p_id INT)
BEGIN
  IF EXISTS (SELECT 1 FROM account WHERE account_id = p_id AND role = 'admin') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Admin accounts can''t be deleted here.';
  END IF;
  DELETE FROM rating        WHERE account_id = p_id;
  DELETE FROM watch_history WHERE account_id = p_id;
  DELETE FROM profile_genre WHERE account_id = p_id;
  DELETE FROM profile_tag   WHERE account_id = p_id;
  DELETE FROM profile       WHERE account_id = p_id;
  DELETE FROM account       WHERE account_id = p_id;
END$$

DROP PROCEDURE IF EXISTS sp_report_popularity$$
CREATE PROCEDURE sp_report_popularity()
  SELECT m.title, COUNT(*) AS viewers, SUM(w.watch_count) AS total_watches
    FROM watch_history w JOIN movie m ON m.movie_id = w.movie_id
   GROUP BY m.movie_id, m.title ORDER BY total_watches DESC, viewers DESC LIMIT 10$$

DROP PROCEDURE IF EXISTS sp_report_top_rated$$
CREATE PROCEDURE sp_report_top_rated(IN p_min INT)
  SELECT m.title, ROUND(AVG(r.score), 2) AS avg_score, COUNT(*) AS rating_count
    FROM rating r JOIN movie m ON m.movie_id = r.movie_id
   GROUP BY m.movie_id, m.title HAVING COUNT(*) >= p_min
   ORDER BY avg_score DESC, rating_count DESC LIMIT 10$$

DELIMITER ;
