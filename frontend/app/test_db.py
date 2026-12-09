import mysql.connector

try:
    conn = mysql.connector.connect(
        host="localhost",
        port=3306,
        user="root",
        password="Jhilmil@09",
        database="movie_db"
    )

    print("Successfully connected to MySQL!")

    cursor = conn.cursor()
    cursor.execute("SHOW TABLES")

    print("Tables in database:")

    for table in cursor.fetchall():
        print(table)

    cursor.close()
    conn.close()

except mysql.connector.Error as e:
    print("Database connection failed!")
    print("Error:", e)