USE movie_db;

-- Skip this line if you already added the column
ALTER TABLE account ADD COLUMN role VARCHAR(20) NOT NULL DEFAULT 'user';

DROP PROCEDURE IF EXISTS sp_get_login;
DROP PROCEDURE IF EXISTS sp_register_account;
DROP PROCEDURE IF EXISTS sp_list_subscriptions;
DROP PROCEDURE IF EXISTS sp_list_genres;
DROP PROCEDURE IF EXISTS sp_list_tags;
DROP PROCEDURE IF EXISTS sp_list_profiles;
DROP PROCEDURE IF EXISTS sp_create_profile;
DROP PROCEDURE IF EXISTS sp_rename_profile;
DROP PROCEDURE IF EXISTS sp_delete_profile;
DROP PROCEDURE IF EXISTS sp_search_movies;
DROP PROCEDURE IF EXISTS sp_get_movie;
DROP PROCEDURE IF EXISTS sp_rate_movie;
DROP PROCEDURE IF EXISTS sp_delete_rating;
DROP PROCEDURE IF EXISTS sp_my_ratings;
DROP PROCEDURE IF EXISTS sp_record_watch;
DROP PROCEDURE IF EXISTS sp_get_history;
DROP PROCEDURE IF EXISTS sp_delete_watch;
DROP PROCEDURE IF EXISTS sp_get_favourites;
DROP PROCEDURE IF EXISTS sp_set_favourites;
DROP PROCEDURE IF EXISTS sp_recommend;
DROP PROCEDURE IF EXISTS sp_add_movie;
DROP PROCEDURE IF EXISTS sp_update_movie;
DROP PROCEDURE IF EXISTS sp_delete_movie;
DROP PROCEDURE IF EXISTS sp_list_people;
DROP PROCEDURE IF EXISTS sp_add_person;
DROP PROCEDURE IF EXISTS sp_update_person;
DROP PROCEDURE IF EXISTS sp_delete_person;
DROP PROCEDURE IF EXISTS sp_add_tag;
DROP PROCEDURE IF EXISTS sp_update_tag;
DROP PROCEDURE IF EXISTS sp_delete_tag;
DROP PROCEDURE IF EXISTS sp_add_subscription;
DROP PROCEDURE IF EXISTS sp_update_subscription;
DROP PROCEDURE IF EXISTS sp_delete_subscription;
DROP PROCEDURE IF EXISTS sp_list_accounts;
DROP PROCEDURE IF EXISTS sp_delete_account;
DROP PROCEDURE IF EXISTS sp_report_popularity;
DROP PROCEDURE IF EXISTS sp_report_top_rated;

DELIMITER //

-- ============================ accounts ============================
CREATE PROCEDURE sp_get_login(IN p_username VARCHAR(100))
BEGIN
    SELECT account_id, username, email, role, subscription_id, password AS password_hash
    FROM account WHERE username = p_username;
END //

CREATE PROCEDURE sp_register_account(
    IN p_username VARCHAR(64), IN p_email VARCHAR(128),
    IN p_password_hash VARCHAR(256), IN p_subscription_id INT)
BEGIN
    DECLARE v_acct INT;
    DECLARE v_pid INT;
    IF EXISTS (SELECT 1 FROM account WHERE username = p_username) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That username is taken.';
    END IF;
    IF EXISTS (SELECT 1 FROM account WHERE email = p_email) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That email is already registered.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM subscription WHERE subscription_id = p_subscription_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Choose a valid plan.';
    END IF;
    INSERT INTO account (username, email, password, subscription_id, role)
    VALUES (p_username, p_email, p_password_hash, p_subscription_id, 'user');
    SET v_acct = LAST_INSERT_ID();
    SELECT COALESCE(MAX(profile_id), 0) + 1 INTO v_pid FROM profile;
    INSERT INTO profile (account_id, profile_id, profile_name) VALUES (v_acct, v_pid, p_username);
END //

CREATE PROCEDURE sp_list_subscriptions()
BEGIN
    SELECT subscription_id, plan_name, monthly_price FROM subscription ORDER BY monthly_price;
END //

CREATE PROCEDURE sp_list_genres()
BEGIN
    SELECT genre_id, genre_name FROM genre ORDER BY genre_id;
END //

CREATE PROCEDURE sp_list_tags()
BEGIN
    SELECT tag_id, tag_text FROM tag ORDER BY tag_text;
END //

-- ============================ profiles ============================
CREATE PROCEDURE sp_list_profiles(IN p_account_id INT)
BEGIN
    SELECT profile_id, account_id, profile_name
    FROM profile WHERE account_id = p_account_id ORDER BY profile_id;
END //

CREATE PROCEDURE sp_create_profile(IN p_account_id INT, IN p_name VARCHAR(64))
BEGIN
    DECLARE v_pid INT;
    IF (SELECT COUNT(*) FROM profile WHERE account_id = p_account_id) >= 4 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'An account can have at most 4 profiles.';
    END IF;
    IF EXISTS (SELECT 1 FROM profile WHERE account_id = p_account_id AND profile_name = p_name) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You already have a profile with that name.';
    END IF;
    SELECT COALESCE(MAX(profile_id), 0) + 1 INTO v_pid FROM profile;
    INSERT INTO profile (account_id, profile_id, profile_name) VALUES (p_account_id, v_pid, p_name);
END //

CREATE PROCEDURE sp_rename_profile(IN p_account_id INT, IN p_profile_id INT, IN p_name VARCHAR(64))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM profile WHERE account_id = p_account_id AND profile_id = p_profile_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That profile isn''t on your account.';
    END IF;
    IF EXISTS (SELECT 1 FROM profile WHERE account_id = p_account_id AND profile_name = p_name
               AND profile_id <> p_profile_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You already have a profile with that name.';
    END IF;
    UPDATE profile SET profile_name = p_name
    WHERE account_id = p_account_id AND profile_id = p_profile_id;
END //

CREATE PROCEDURE sp_delete_profile(IN p_account_id INT, IN p_profile_id INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM profile WHERE account_id = p_account_id AND profile_id = p_profile_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That profile isn''t on your account.';
    END IF;
    IF (SELECT COUNT(*) FROM profile WHERE account_id = p_account_id) <= 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'An account must keep at least one profile.';
    END IF;
    DELETE FROM profile WHERE account_id = p_account_id AND profile_id = p_profile_id;
END //

-- ============================ movies ============================
CREATE PROCEDURE sp_search_movies(IN p_q VARCHAR(256), IN p_genre INT, IN p_limit INT, IN p_offset INT)
BEGIN
    SELECT m.movie_id, m.title,
           (SELECT GROUP_CONCAT(g.genre_name ORDER BY g.genre_id SEPARATOR ', ')
              FROM movie_genre mg JOIN genre g ON g.genre_id = mg.genre_id
             WHERE mg.movie_id = m.movie_id) AS genres,
           (SELECT CAST(ROUND(AVG(r.score), 2) AS DOUBLE) FROM rating r WHERE r.movie_id = m.movie_id) AS avg_score,
           (SELECT COUNT(*) FROM rating r WHERE r.movie_id = m.movie_id) AS rating_count
    FROM movie m
    WHERE (p_q IS NULL OR p_q = '' OR m.title LIKE CONCAT('%', p_q, '%'))
      AND (p_genre IS NULL OR p_genre = 0
           OR EXISTS (SELECT 1 FROM movie_genre mg WHERE mg.movie_id = m.movie_id AND mg.genre_id = p_genre))
    ORDER BY m.title
    LIMIT p_limit OFFSET p_offset;

    SELECT COUNT(*) AS total
    FROM movie m
    WHERE (p_q IS NULL OR p_q = '' OR m.title LIKE CONCAT('%', p_q, '%'))
      AND (p_genre IS NULL OR p_genre = 0
           OR EXISTS (SELECT 1 FROM movie_genre mg WHERE mg.movie_id = m.movie_id AND mg.genre_id = p_genre));
END //

CREATE PROCEDURE sp_get_movie(IN p_movie_id INT, IN p_profile_id INT)
BEGIN
    DECLARE v_acct INT;
    SELECT account_id INTO v_acct FROM profile WHERE profile_id = p_profile_id LIMIT 1;

    -- 1. card
    SELECT m.movie_id, m.title,
           (SELECT GROUP_CONCAT(g.genre_name ORDER BY g.genre_id SEPARATOR ', ')
              FROM movie_genre mg JOIN genre g ON g.genre_id = mg.genre_id
             WHERE mg.movie_id = m.movie_id) AS genres,
           (SELECT CAST(ROUND(AVG(r.score), 2) AS DOUBLE) FROM rating r WHERE r.movie_id = m.movie_id) AS avg_score,
           (SELECT COUNT(*) FROM rating r WHERE r.movie_id = m.movie_id) AS rating_count
    FROM movie m WHERE m.movie_id = p_movie_id;

    -- 2. genres
    SELECT g.genre_id, g.genre_name
    FROM movie_genre mg JOIN genre g ON g.genre_id = mg.genre_id
    WHERE mg.movie_id = p_movie_id ORDER BY g.genre_id;

    -- 3. tags
    SELECT t.tag_id, t.tag_text
    FROM movie_tag mt JOIN tag t ON t.tag_id = mt.tag_id
    WHERE mt.movie_id = p_movie_id ORDER BY t.tag_text;

    -- 4. people
    SELECT p.name,
           CONCAT_WS(', ', IF(p.is_actor, 'Actor', NULL), IF(p.is_director, 'Director', NULL),
                           IF(p.is_producer, 'Producer', NULL)) AS roles
    FROM movie_person mp JOIN person p ON p.person_id = mp.person_id
    WHERE mp.movie_id = p_movie_id ORDER BY p.name;

    -- 5. this profile's rating
    SELECT CAST(score AS DOUBLE) AS score, DATE_FORMAT(rating_date, '%Y-%m-%d') AS rating_date
    FROM rating WHERE account_id = v_acct AND profile_id = p_profile_id AND movie_id = p_movie_id;

    -- 6. this profile's watch record
    SELECT DATE_FORMAT(watch_date, '%Y-%m-%d') AS watch_date, completion_percent, watch_count
    FROM watch_history WHERE account_id = v_acct AND profile_id = p_profile_id AND movie_id = p_movie_id;
END //

-- ============================ ratings / watch / favourites ============================
CREATE PROCEDURE sp_rate_movie(IN p_profile_id INT, IN p_movie_id INT, IN p_score DECIMAL(2,1))
BEGIN
    DECLARE v_acct INT;
    SELECT account_id INTO v_acct FROM profile WHERE profile_id = p_profile_id LIMIT 1;
    IF v_acct IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That profile doesn''t exist.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM movie WHERE movie_id = p_movie_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That movie doesn''t exist.';
    END IF;
    INSERT INTO rating (account_id, profile_id, movie_id, score)
    VALUES (v_acct, p_profile_id, p_movie_id, p_score)
    ON DUPLICATE KEY UPDATE score = p_score, rating_date = NOW();
END //

CREATE PROCEDURE sp_delete_rating(IN p_profile_id INT, IN p_movie_id INT)
BEGIN
    DELETE FROM rating WHERE profile_id = p_profile_id AND movie_id = p_movie_id
      AND account_id = (SELECT account_id FROM profile WHERE profile_id = p_profile_id LIMIT 1);
END //

CREATE PROCEDURE sp_my_ratings(IN p_profile_id INT)
BEGIN
    SELECT r.movie_id, m.title, CAST(r.score AS DOUBLE) AS score,
           DATE_FORMAT(r.rating_date, '%Y-%m-%d') AS rating_date
    FROM rating r JOIN movie m ON m.movie_id = r.movie_id
    WHERE r.profile_id = p_profile_id
      AND r.account_id = (SELECT account_id FROM profile WHERE profile_id = p_profile_id LIMIT 1)
    ORDER BY r.rating_date DESC;
END //

CREATE PROCEDURE sp_record_watch(IN p_profile_id INT, IN p_movie_id INT, IN p_pct INT)
BEGIN
    DECLARE v_acct INT;
    SELECT account_id INTO v_acct FROM profile WHERE profile_id = p_profile_id LIMIT 1;
    IF v_acct IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That profile doesn''t exist.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM movie WHERE movie_id = p_movie_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That movie doesn''t exist.';
    END IF;
    INSERT INTO watch_history (account_id, profile_id, movie_id, completion_percent, watch_count)
    VALUES (v_acct, p_profile_id, p_movie_id, p_pct, 1)
    ON DUPLICATE KEY UPDATE watch_count = watch_count + 1,
                            completion_percent = p_pct,
                            watch_date = NOW();
END //

CREATE PROCEDURE sp_get_history(IN p_profile_id INT)
BEGIN
    SELECT w.movie_id, m.title, DATE_FORMAT(w.watch_date, '%Y-%m-%d') AS watch_date,
           w.completion_percent, w.watch_count
    FROM watch_history w JOIN movie m ON m.movie_id = w.movie_id
    WHERE w.profile_id = p_profile_id
      AND w.account_id = (SELECT account_id FROM profile WHERE profile_id = p_profile_id LIMIT 1)
    ORDER BY w.watch_date DESC;
END //

CREATE PROCEDURE sp_delete_watch(IN p_profile_id INT, IN p_movie_id INT)
BEGIN
    DELETE FROM watch_history WHERE profile_id = p_profile_id AND movie_id = p_movie_id
      AND account_id = (SELECT account_id FROM profile WHERE profile_id = p_profile_id LIMIT 1);
END //

CREATE PROCEDURE sp_get_favourites(IN p_profile_id INT)
BEGIN
    DECLARE v_acct INT;
    SELECT account_id INTO v_acct FROM profile WHERE profile_id = p_profile_id LIMIT 1;
    SELECT genre_id FROM profile_genre WHERE account_id = v_acct AND profile_id = p_profile_id;
    SELECT tag_id FROM profile_tag WHERE account_id = v_acct AND profile_id = p_profile_id;
END //

CREATE PROCEDURE sp_set_favourites(IN p_profile_id INT, IN p_genre_csv VARCHAR(1000), IN p_tag_csv VARCHAR(1000))
BEGIN
    DECLARE v_acct INT;
    SELECT account_id INTO v_acct FROM profile WHERE profile_id = p_profile_id LIMIT 1;
    IF v_acct IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That profile doesn''t exist.';
    END IF;
    DELETE FROM profile_genre WHERE account_id = v_acct AND profile_id = p_profile_id;
    DELETE FROM profile_tag   WHERE account_id = v_acct AND profile_id = p_profile_id;
    INSERT INTO profile_genre (account_id, profile_id, genre_id)
        SELECT v_acct, p_profile_id, genre_id FROM genre WHERE FIND_IN_SET(genre_id, p_genre_csv) > 0;
    INSERT INTO profile_tag (account_id, profile_id, tag_id)
        SELECT v_acct, p_profile_id, tag_id FROM tag WHERE FIND_IN_SET(tag_id, p_tag_csv) > 0;
END //

CREATE PROCEDURE sp_recommend(IN p_profile_id INT)
BEGIN
    DECLARE v_acct INT;
    SELECT account_id INTO v_acct FROM profile WHERE profile_id = p_profile_id LIMIT 1;
    SELECT movie_id, title, genres, avg_score, rating_count
    FROM (
        SELECT m.movie_id, m.title,
               (SELECT GROUP_CONCAT(g.genre_name ORDER BY g.genre_id SEPARATOR ', ')
                  FROM movie_genre mg JOIN genre g ON g.genre_id = mg.genre_id
                 WHERE mg.movie_id = m.movie_id) AS genres,
               (SELECT CAST(ROUND(AVG(r.score), 2) AS DOUBLE) FROM rating r WHERE r.movie_id = m.movie_id) AS avg_score,
               (SELECT COUNT(*) FROM rating r WHERE r.movie_id = m.movie_id) AS rating_count,
               ( (SELECT COUNT(*) FROM movie_genre mg
                    JOIN profile_genre pg ON pg.genre_id = mg.genre_id
                     AND pg.account_id = v_acct AND pg.profile_id = p_profile_id
                   WHERE mg.movie_id = m.movie_id) * 2
               + (SELECT COUNT(*) FROM movie_tag mt
                    JOIN profile_tag pt ON pt.tag_id = mt.tag_id
                     AND pt.account_id = v_acct AND pt.profile_id = p_profile_id
                   WHERE mt.movie_id = m.movie_id) ) AS match_score
        FROM movie m
        WHERE NOT EXISTS (SELECT 1 FROM watch_history w
                           WHERE w.account_id = v_acct AND w.profile_id = p_profile_id
                             AND w.movie_id = m.movie_id)
    ) x
    ORDER BY match_score DESC, COALESCE(avg_score, 0) DESC
    LIMIT 12;
END //

-- ============================ admin: movies ============================
CREATE PROCEDURE sp_add_movie(IN p_title VARCHAR(256), IN p_genre_csv VARCHAR(1000))
BEGIN
    DECLARE v_id INT;
    IF EXISTS (SELECT 1 FROM movie WHERE title = p_title) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A movie with that title already exists.';
    END IF;
    IF (SELECT COUNT(*) FROM genre WHERE FIND_IN_SET(genre_id, p_genre_csv) > 0) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A movie needs at least one valid genre.';
    END IF;
    SELECT COALESCE(MAX(movie_id), 0) + 1 INTO v_id FROM movie;
    INSERT INTO movie (movie_id, title) VALUES (v_id, p_title);
    INSERT INTO movie_genre (movie_id, genre_id)
        SELECT v_id, genre_id FROM genre WHERE FIND_IN_SET(genre_id, p_genre_csv) > 0;
END //

CREATE PROCEDURE sp_update_movie(IN p_mid INT, IN p_title VARCHAR(256), IN p_genre_csv VARCHAR(1000))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM movie WHERE movie_id = p_mid) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That movie doesn''t exist.';
    END IF;
    IF EXISTS (SELECT 1 FROM movie WHERE title = p_title AND movie_id <> p_mid) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A movie with that title already exists.';
    END IF;
    IF (SELECT COUNT(*) FROM genre WHERE FIND_IN_SET(genre_id, p_genre_csv) > 0) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A movie needs at least one valid genre.';
    END IF;
    UPDATE movie SET title = p_title WHERE movie_id = p_mid;
    DELETE FROM movie_genre WHERE movie_id = p_mid;
    INSERT INTO movie_genre (movie_id, genre_id)
        SELECT p_mid, genre_id FROM genre WHERE FIND_IN_SET(genre_id, p_genre_csv) > 0;
END //

CREATE PROCEDURE sp_delete_movie(IN p_mid INT)
BEGIN
    DELETE FROM movie WHERE movie_id = p_mid;
END //

-- ============================ admin: people ============================
CREATE PROCEDURE sp_list_people()
BEGIN
    SELECT person_id, name, DATE_FORMAT(dob, '%Y-%m-%d') AS dob, nationality,
           CONCAT_WS(',', IF(is_actor, 'Actor', NULL), IF(is_director, 'Director', NULL),
                          IF(is_producer, 'Producer', NULL)) AS roles,
           CONCAT_WS(', ', IF(is_actor, 'Actor', NULL), IF(is_director, 'Director', NULL),
                           IF(is_producer, 'Producer', NULL)) AS roles_text
    FROM person ORDER BY name;
END //

CREATE PROCEDURE sp_add_person(IN p_name VARCHAR(128), IN p_dob VARCHAR(20),
                               IN p_nat VARCHAR(128), IN p_roles_csv VARCHAR(100))
BEGIN
    DECLARE v_id INT;
    IF FIND_IN_SET('Actor', p_roles_csv) = 0 AND FIND_IN_SET('Director', p_roles_csv) = 0
       AND FIND_IN_SET('Producer', p_roles_csv) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Pick at least one role.';
    END IF;
    SELECT COALESCE(MAX(person_id), 0) + 1 INTO v_id FROM person;
    INSERT INTO person (person_id, name, dob, nationality, is_actor, is_director, is_producer)
    VALUES (v_id, p_name, NULLIF(p_dob, ''), NULLIF(p_nat, ''),
            FIND_IN_SET('Actor', p_roles_csv) > 0,
            FIND_IN_SET('Director', p_roles_csv) > 0,
            FIND_IN_SET('Producer', p_roles_csv) > 0);
END //

CREATE PROCEDURE sp_update_person(IN p_pid INT, IN p_name VARCHAR(128), IN p_dob VARCHAR(20),
                                  IN p_nat VARCHAR(128), IN p_roles_csv VARCHAR(100))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM person WHERE person_id = p_pid) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That person doesn''t exist.';
    END IF;
    IF FIND_IN_SET('Actor', p_roles_csv) = 0 AND FIND_IN_SET('Director', p_roles_csv) = 0
       AND FIND_IN_SET('Producer', p_roles_csv) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Pick at least one role.';
    END IF;
    UPDATE person
    SET name = p_name, dob = NULLIF(p_dob, ''), nationality = NULLIF(p_nat, ''),
        is_actor = FIND_IN_SET('Actor', p_roles_csv) > 0,
        is_director = FIND_IN_SET('Director', p_roles_csv) > 0,
        is_producer = FIND_IN_SET('Producer', p_roles_csv) > 0
    WHERE person_id = p_pid;
END //

CREATE PROCEDURE sp_delete_person(IN p_pid INT)
BEGIN
    DELETE FROM person WHERE person_id = p_pid;   -- blocked by FK if linked to movies
END //

-- ============================ admin: tags ============================
CREATE PROCEDURE sp_add_tag(IN p_text VARCHAR(128))
BEGIN
    IF EXISTS (SELECT 1 FROM tag WHERE tag_text = p_text) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That tag already exists.';
    END IF;
    INSERT INTO tag (tag_text) VALUES (p_text);
END //

CREATE PROCEDURE sp_update_tag(IN p_tid INT, IN p_text VARCHAR(128))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM tag WHERE tag_id = p_tid) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That tag doesn''t exist.';
    END IF;
    IF EXISTS (SELECT 1 FROM tag WHERE tag_text = p_text AND tag_id <> p_tid) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That tag already exists.';
    END IF;
    UPDATE tag SET tag_text = p_text WHERE tag_id = p_tid;
END //

CREATE PROCEDURE sp_delete_tag(IN p_tid INT)
BEGIN
    DELETE FROM tag WHERE tag_id = p_tid;
END //

-- ============================ admin: subscriptions ============================
CREATE PROCEDURE sp_add_subscription(IN p_plan VARCHAR(64), IN p_price DECIMAL(6,2))
BEGIN
    IF EXISTS (SELECT 1 FROM subscription WHERE plan_name = p_plan) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That plan already exists.';
    END IF;
    INSERT INTO subscription (plan_name, monthly_price) VALUES (p_plan, p_price);
END //

CREATE PROCEDURE sp_update_subscription(IN p_sid INT, IN p_plan VARCHAR(64), IN p_price DECIMAL(6,2))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM subscription WHERE subscription_id = p_sid) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That plan doesn''t exist.';
    END IF;
    IF EXISTS (SELECT 1 FROM subscription WHERE plan_name = p_plan AND subscription_id <> p_sid) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'That plan already exists.';
    END IF;
    UPDATE subscription SET plan_name = p_plan, monthly_price = p_price WHERE subscription_id = p_sid;
END //

CREATE PROCEDURE sp_delete_subscription(IN p_sid INT)
BEGIN
    IF EXISTS (SELECT 1 FROM account WHERE subscription_id = p_sid) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This plan is in use by accounts, so it can''t be deleted.';
    END IF;
    DELETE FROM subscription WHERE subscription_id = p_sid;
END //

-- ============================ admin: accounts / reports ============================
CREATE PROCEDURE sp_list_accounts()
BEGIN
    SELECT a.account_id, a.username, a.email, a.role, s.plan_name,
           (SELECT COUNT(*) FROM profile p WHERE p.account_id = a.account_id) AS profile_count
    FROM account a JOIN subscription s ON s.subscription_id = a.subscription_id
    ORDER BY a.account_id;
END //

CREATE PROCEDURE sp_delete_account(IN p_aid INT)
BEGIN
    IF EXISTS (SELECT 1 FROM account WHERE account_id = p_aid AND role = 'admin') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Admin accounts can''t be deleted here.';
    END IF;
    DELETE FROM account WHERE account_id = p_aid;   -- profiles, ratings, history cascade
END //

CREATE PROCEDURE sp_report_popularity()
BEGIN
    SELECT m.title, COUNT(*) AS viewers, CAST(SUM(w.watch_count) AS SIGNED) AS total_watches
    FROM watch_history w JOIN movie m ON m.movie_id = w.movie_id
    GROUP BY m.movie_id, m.title
    ORDER BY total_watches DESC, viewers DESC
    LIMIT 10;
END //

CREATE PROCEDURE sp_report_top_rated(IN p_min_ratings INT)
BEGIN
    SELECT m.title, CAST(ROUND(AVG(r.score), 2) AS DOUBLE) AS avg_score, COUNT(*) AS rating_count
    FROM rating r JOIN movie m ON m.movie_id = r.movie_id
    GROUP BY m.movie_id, m.title
    HAVING COUNT(*) >= p_min_ratings
    ORDER BY avg_score DESC, rating_count DESC
    LIMIT 10;
END //

DELIMITER ;