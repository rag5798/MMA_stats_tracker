from dotenv import load_dotenv
from mysql import connector
import os

def db_connection():
    load_dotenv()
    conn = connector.connect(host=os.getenv("DB_Host"), user=os.getenv("DB_User"), password=os.getenv("DB_Pass"), database=os.getenv("DB_Name"))
    cursor = conn.cursor()
    return(conn, cursor)