create database if not exists movie_db;
use movie_db;

CREATE TABLE subscription (
                              subscription_id INT AUTO_INCREMENT PRIMARY KEY,
                              plan_name VARCHAR(64) NOT NULL UNIQUE,
                              monthly_price DECIMAL(6, 2) NOT NULL,
                              CONSTRAINT chk_sub_price CHECK (monthly_price >= 0)
);

CREATE TABLE genre (
                       genre_id INT AUTO_INCREMENT PRIMARY KEY,
                       genre_name ENUM(
        'Action', 'Adventure', 'Animation', 'Children''s', 'Comedy',
        'Crime', 'Documentary', 'Drama', 'Fantasy', 'Film-Noir',
        'Horror', 'Musical', 'Mystery', 'Romance', 'Sci-Fi',
        'Thriller', 'War', 'Western'
    ) NOT NULL UNIQUE
);

CREATE TABLE tag (
                     tag_id INT AUTO_INCREMENT PRIMARY KEY,
                     tag_text VARCHAR(128) NOT NULL UNIQUE
);

CREATE TABLE movie (
                       movie_id INT PRIMARY KEY,
                       title VARCHAR(256) NOT NULL
);

CREATE TABLE person (
                        person_id INT PRIMARY KEY,
                        name VARCHAR(128) NOT NULL,
                        dob DATE,
                        nationality VARCHAR(128),
                        is_actor BOOL NOT NULL,
                        is_director BOOL NOT NULL,
                        is_producer BOOL NOT NULL,
                        CONSTRAINT chk_person_subtype CHECK (
                            is_actor = TRUE OR is_director = TRUE OR is_producer = TRUE
                            )
);

CREATE TABLE account (
                         account_id INT AUTO_INCREMENT PRIMARY KEY,
                         username VARCHAR(64) NOT NULL UNIQUE,
                         email VARCHAR(128) NOT NULL UNIQUE,
                         password VARCHAR(256) NOT NULL,
                         subscription_id INT NOT NULL,
                         CONSTRAINT account_sub_fk FOREIGN KEY (subscription_id)
                             REFERENCES subscription(subscription_id)
                             ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE profile (
                         account_id INT NOT NULL,
                         profile_id INT NOT NULL,
                         profile_name VARCHAR(64) NOT NULL,
                         CONSTRAINT profile_pk PRIMARY KEY (account_id, profile_id),
                         CONSTRAINT profile_name_uq UNIQUE (account_id, profile_name),
                         CONSTRAINT profile_account_fk FOREIGN KEY (account_id)
                             REFERENCES account(account_id)
                             ON UPDATE CASCADE ON DELETE CASCADE
);

CREATE TABLE movie_genre (
                             movie_id INT NOT NULL,
                             genre_id INT NOT NULL,
                             CONSTRAINT movie_genre_pk PRIMARY KEY (movie_id, genre_id),
                             CONSTRAINT mg_movie_fk FOREIGN KEY (movie_id)
                                 REFERENCES movie(movie_id)
                                 ON UPDATE CASCADE ON DELETE CASCADE,
                             CONSTRAINT mg_genre_fk FOREIGN KEY (genre_id)
                                 REFERENCES genre(genre_id)
                                 ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE movie_tag (
                           movie_id INT NOT NULL,
                           tag_id INT NOT NULL,
                           CONSTRAINT movie_tag_pk PRIMARY KEY (movie_id, tag_id),
                           CONSTRAINT mt_movie_fk FOREIGN KEY (movie_id)
                               REFERENCES movie(movie_id)
                               ON UPDATE CASCADE ON DELETE CASCADE,
                           CONSTRAINT mt_tag_fk FOREIGN KEY (tag_id)
                               REFERENCES tag(tag_id)
                               ON UPDATE CASCADE ON DELETE CASCADE
);

CREATE TABLE movie_person (
                              movie_id INT NOT NULL,
                              person_id INT NOT NULL,
                              CONSTRAINT movie_person_pk PRIMARY KEY (movie_id, person_id),
                              CONSTRAINT mp_movie_fk FOREIGN KEY (movie_id)
                                  REFERENCES movie(movie_id)
                                  ON UPDATE CASCADE ON DELETE CASCADE,
                              CONSTRAINT mp_person_fk FOREIGN KEY (person_id)
                                  REFERENCES person(person_id)
                                  ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE profile_genre (
                               account_id INT NOT NULL,
                               profile_id INT NOT NULL,
                               genre_id INT NOT NULL,
                               CONSTRAINT profile_genre_pk PRIMARY KEY (account_id, profile_id, genre_id),
                               CONSTRAINT pg_profile_fk FOREIGN KEY (account_id, profile_id)
                                   REFERENCES profile(account_id, profile_id)
                                   ON UPDATE CASCADE ON DELETE CASCADE,
                               CONSTRAINT pg_genre_fk FOREIGN KEY (genre_id)
                                   REFERENCES genre(genre_id)
                                   ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE profile_tag (
                             account_id INT NOT NULL,
                             profile_id INT NOT NULL,
                             tag_id INT NOT NULL,
                             CONSTRAINT profile_tag_pk PRIMARY KEY (account_id, profile_id, tag_id),
                             CONSTRAINT pt_profile_fk FOREIGN KEY (account_id, profile_id)
                                 REFERENCES profile(account_id, profile_id)
                                 ON UPDATE CASCADE ON DELETE CASCADE,
                             CONSTRAINT pt_tag_fk FOREIGN KEY (tag_id)
                                 REFERENCES tag(tag_id)
                                 ON UPDATE CASCADE ON DELETE CASCADE
);

-- 4. User Activity Entities (Load Fourth)
CREATE TABLE rating (
                        rating_id INT AUTO_INCREMENT PRIMARY KEY,
                        account_id INT NOT NULL,
                        profile_id INT NOT NULL,
                        movie_id INT NOT NULL,
                        score DECIMAL(2, 1) NOT NULL,
                        rating_date DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
                        CONSTRAINT rating_profile_movie_uq UNIQUE (account_id, profile_id, movie_id),
                        CONSTRAINT chk_rating_score CHECK (
                            score IN (0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 4.5, 5.0)
                            ),
                        CONSTRAINT rating_profile_fk FOREIGN KEY (account_id, profile_id)
                            REFERENCES profile(account_id, profile_id)
                            ON UPDATE CASCADE ON DELETE CASCADE,
                        CONSTRAINT rating_movie_fk FOREIGN KEY (movie_id)
                            REFERENCES movie(movie_id)
                            ON UPDATE CASCADE ON DELETE CASCADE
);

CREATE TABLE watch_history (
                               watch_id INT AUTO_INCREMENT PRIMARY KEY,
                               account_id INT NOT NULL,
                               profile_id INT NOT NULL,
                               movie_id INT NOT NULL,
                               watch_date DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
                               completion_percent INT NOT NULL,
                               watch_count INT NOT NULL DEFAULT 1,
                               CONSTRAINT wh_profile_movie_uq UNIQUE (account_id, profile_id, movie_id),
                               CONSTRAINT chk_wh_completion CHECK (completion_percent BETWEEN 0 AND 100),
                               CONSTRAINT chk_wh_count CHECK (watch_count >= 1),
                               CONSTRAINT wh_profile_fk FOREIGN KEY (account_id, profile_id)
                                   REFERENCES profile(account_id, profile_id)
                                   ON UPDATE CASCADE ON DELETE CASCADE,
                               CONSTRAINT wh_movie_fk FOREIGN KEY (movie_id)
                                   REFERENCES movie(movie_id)
                                   ON UPDATE CASCADE ON DELETE CASCADE
);