from selenium.common import NoSuchElementException
from selenium.webdriver.support.wait import WebDriverWait
from selenium.webdriver.support import expected_conditions as EC
from selenium import webdriver
from selenium.webdriver.common.by import By
import queue
import threading
import random
import time
import datetime
import os
from dotenv import load_dotenv
from mysql import connector
from concurrent.futures import ThreadPoolExecutor

class page_scrapper:
    ufc_events="https://www.ufcstats.com/statistics/events/completed?page=all"
    ufc_fighters="https://www.ufcstats.com/statistics/fighters?char=a&page=all"
    lock = threading.Lock()
    
    def __init__(self):
        self.conn = connector.connect(host=os.getenv("DB_Host"), user=os.getenv("DB_User"), password=os.getenv("DB_Pass"), database=os.getenv("DB_Name"))
        self.cursor = self.conn.cursor()
        with self.lock:
            self.browser = webdriver.Firefox()
        self.results = []
        self.url = ""
 

    def fetch_links(self):
        try:
            #Gets Event links
            self.browser.get(f"{self.ufc_events}")
            wait = WebDriverWait(self.browser, timeout=7)
            wait.until(EC.title_contains("| UFC"))
            links = self.browser.find_elements(by=By.CLASS_NAME, value="b-link")
            dates = self.browser.find_elements(by=By.CLASS_NAME, value="b-statistics__date")
            events = []
            for event_link, date in zip(links, dates):
                if datetime.datetime.strptime(date.text.strip(), "%B %d, %Y").date() < datetime.date.today():
                    events.append(extract_id(event_link.get_attribute("href")))


            #Gets Fight links
            check_set_events = set([])
            check_set_fights = set([])
            if os.path.exists("events_done.txt"):
                with open("events_done.txt") as file:
                    check_set_events = {n for n in file.read().splitlines()}
            if os.path.exists("fight_urls.txt"):
                        with open("fight_urls.txt") as file:
                            check_set_fights = {n for n in file.read().splitlines()}
            
            for event_id in events:
                if event_id in check_set_events:
                    continue
                try:
                    time.sleep(random.uniform(1,4))
                    self.browser.get(make_url(event_id, "event"))
                    wait = WebDriverWait(self.browser, timeout=7)
                    wait.until(EC.title_contains("| UFC"))
                    fight_links = self.browser.find_elements(by=By.CSS_SELECTOR, value="tbody > tr.b-fight-details__table-row")
                    if len(fight_links) == 0:
                        raise ValueError("no fight IDs found")
                    for n in fight_links:
                        try:
                            fight_href = n.get_attribute("data-href")
                        except Exception as e:
                            with open("log.txt", "a") as file:
                                file.write(type(e).__name__ + "\n")
                                continue
                        if fight_href is None:
                            with open("log.txt", "a") as file:
                                file.write("fight_href is None Triggered " + event_id + ": " + make_url(event_id, "event") + "\n")
                            continue
                        fight_id = extract_id(fight_href)
                        if fight_id not in check_set_fights:
                            with open("fight_urls.txt", "a") as file:
                                file.write(fight_id + "\n")
                            check_set_fights.add(fight_id)
                    with open("events_done.txt", "a") as file:
                        file.write(event_id + "\n")
                except Exception as e:
                    with open("log.txt", "a") as file:
                        file.write(type(e).__name__ + " " + event_id + ": " + make_url(event_id, "event") + "\n")

            #Get fighter links
            alphabet = range(ord("a"), ord("z") + 1)

            for letter in alphabet:
                time.sleep(random.randrange(0, 5))
                self.browser.get(f"https://www.ufcstats.com/statistics/fighters?char={chr(letter)}&page=all")
                wait = WebDriverWait(self.browser, timeout=7)
                wait.until(EC.title_contains("| UFC"))

                
                fighter_rows = self.browser.find_elements(by=By.CSS_SELECTOR, value="tbody > tr.b-statistics__table-row")
                fighter_links = []
                for element in fighter_rows:
                    try:
                        fighter_href = element.find_element(by=By.CSS_SELECTOR, value="td > a").get_attribute("href")
                        fighter_links.append(extract_id(fighter_href))
                    except NoSuchElementException:
                        continue

                check_set_fighters = set([])
                if os.path.exists("fighter_urls.txt"):
                    with open("fighter_urls.txt", "r") as file:
                        check_set_fighters = {n for n in file.read().splitlines()}
                
                for fighter_id in fighter_links:
                    if fighter_id in check_set_fighters or fighter_id == "":
                        continue
                    else:
                        with open("fighter_urls.txt", "a") as file:
                            file.write(fighter_id + "\n")
                            check_set_fighters.add(fighter_id)
        finally:
            self.browser.quit()

    def fetch_raw(self, page_id, page_type):
        #Check if it exists
        sql = "SELECT ufc_id FROM raw_page WHERE ufc_id = %s AND page_type = %s"
        self.cursor.execute(sql, (page_id, page_type))
        raw_page_table = self.cursor.fetchone()
        if raw_page_table is not None:
            return

        #Get the url
        time.sleep(random.uniform(1, 4))
        self.browser.get(make_url(page_id, page_type))
        wait = WebDriverWait(self.browser, timeout=7)
        wait.until(EC.title_contains("| UFC"))

        body = self.browser.find_element(by=By.CSS_SELECTOR, value="body")

        sql = "INSERT INTO raw_page(ufc_id, page_type, html) VALUES (%s, %s, %s)"
        self.cursor.execute(sql, (page_id, page_type, body.get_attribute("innerHTML")))
        self.conn.commit()

    def cleanup(self):
        self.cursor.close()
        self.conn.close()
        self.browser.quit()

def worker(link_queue: queue.Queue):
    time.sleep(random.randrange(0, 5))
    scrape = page_scrapper()
    try:

        while not link_queue.empty():
            page_id, item_type =  link_queue.get_nowait()
            try:
                scrape.fetch_raw(page_id, item_type)
            except Exception as e:
                with open("log.txt", "a") as file:
                    file.write(page_id + ": " + type(e).__name__ + "\n")
    except queue.Empty:
        print("empty")
        return
    except Exception as e:
        with open("log.txt", "a") as file:
            file.write(page_id + ": " + type(e).__name__ + "\n")
        raise
    finally:
        scrape.cleanup()

def extract_id(url: str):
        old_url = url.strip().split("/")
        url_id = old_url[-1]
        return url_id

def make_url(url_id:str, url_type:str):
    url = f"https://www.ufcstats.com/{url_type}-details/" + url_id
    return url





if __name__ == "__main__":
    load_dotenv(".env")
    link_queue = queue.Queue()
    scrapper = page_scrapper()
    scrapper.fetch_links()

    if os.path.exists("fight_urls.txt") and os.path.exists("events_done.txt") and os.path.exists("fighter_urls.txt"):
        with open("fight_urls.txt", "r") as file:
            fight_link_list =  file.readlines()
            for link in fight_link_list:
                link_queue.put((link.strip(), "fight"))
            file.close()
        with open("events_done.txt", "r") as file:
            event_link_list =  file.readlines()
            for link in event_link_list:
                link_queue.put((link.strip(), "event"))
            file.close()
        with open("fighter_urls.txt", "r") as file:
            fighter_link_list =  file.readlines()
            for link in fighter_link_list:
                link_queue.put((link.strip(), "fighter"))
            file.close()

        with ThreadPoolExecutor(max_workers=4) as pool:
            workers = []
            for _ in range(0, 4):
                workers.append(pool.submit(worker, link_queue))
            for thread in workers:
                thread.result()
    else:
        print("file Missing")
    
    

    