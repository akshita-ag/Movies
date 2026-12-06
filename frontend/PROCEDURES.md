# Procedure contract (front end -> schema owner)

Every procedure returns result sets as listed. Raise rule violations with
`SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '<user-readable sentence>'`; the app shows that text as-is.

| Procedure | Args | Result sets (columns) |
|---|---|---|
| sp_get_login | username | 1: account_id, username, password (or password_hash), role optional, defaults to 'user' (0 rows if none) |
| sp_register_account | username, email, password_hash, subscription_id | none. Must also create one default profile |
| sp_list_subscriptions | | subscription_id, plan_name, monthly_price |
| sp_list_genres | | genre_id, genre_name |
| sp_list_tags | | tag_id, tag_text |
| sp_list_profiles | account_id | profile_id, profile_name |
| sp_create_profile | account_id, name | none. Trigger/proc: max 4, unique name per account |
| sp_rename_profile | account_id, profile_id, name | none |
| sp_delete_profile | account_id, profile_id | none. Cascades ratings/history/favourites; block deleting the last profile |
| sp_search_movies | q ('' = all), genre_id (NULL = all), limit, offset | 1: movie_id, title, genres (comma+space joined names), avg_score, rating_count; 2: total |
| sp_get_movie | movie_id, account_id, profile_id | 1: card row (as above); 2: genre_id, genre_name; 3: tag_id, tag_text; 4: name, roles (text), from movie_person; 5: score, rating_date (my rating, 0-1 rows); 6: watch_date, completion_percent, watch_count (0-1 rows) |
| sp_rate_movie | account_id, profile_id, movie_id, score | none. Upsert; score 0.5-5 step 0.5 |
| sp_delete_rating | account_id, profile_id, movie_id | none |
| sp_my_ratings | account_id, profile_id | movie_id, title, score, rating_date |
| sp_record_watch | account_id, profile_id, movie_id, completion_percent | none. Insert, or watch_count+1 and update date/percent |
| sp_get_history | account_id, profile_id | movie_id, title, watch_date, completion_percent, watch_count |
| sp_delete_watch | account_id, profile_id, movie_id | none |
| sp_get_favourites | account_id, profile_id | 1: genre_id; 2: tag_id |
| sp_set_favourites | account_id, profile_id, genre_ids_csv, tag_ids_csv | none. Replaces the profile's sets ('' = none) |
| sp_recommend | account_id, profile_id | same columns as the movie card row; up to 12 |
| sp_add_movie / sp_update_movie | (title, genre_ids_csv) / (movie_id, title, genre_ids_csv) | none. Require >= 1 genre |
| sp_delete_movie | movie_id | none |
| sp_list_people | | person_id, name, dob (YYYY-MM-DD), nationality, roles_text ('Actor, Director') |
| sp_add_person / sp_update_person | (name, dob, nationality, roles_csv) / (person_id, ...) | none. roles_csv from Actor,Director,Producer, >= 1; map to is_actor/is_director/is_producer |
| sp_delete_person | person_id | none. Blocked (RESTRICT FK) while linked in movie_person |
| sp_add_tag / sp_update_tag / sp_delete_tag | (text) / (tag_id, text) / (tag_id) | none |
| sp_add_subscription / sp_update_subscription / sp_delete_subscription | (plan, price) / (id, plan, price) / (id) | none. Block delete if in use |
| sp_list_accounts | | account_id, username, email, role, plan_name, profile_count |
| sp_delete_account | account_id | none. Cascades everything |
| sp_report_popularity | | title, viewers, total_watches (top 10) |
| sp_report_top_rated | min_ratings | title, avg_score, rating_count (top 10) |

Notes: `password_hash` is produced by Python (werkzeug), so the column must be VARCHAR(255) and
seed accounts need werkzeug hashes. Accounts need a `role` column (or equivalent) for admin vs user.

Profiles: the key is (account_id, profile_id). profile_id is 1-4 within an account (not global), so every
profile-scoped procedure takes both. Max 4 / min 1 profiles per account is enforced in the procedures/triggers.
