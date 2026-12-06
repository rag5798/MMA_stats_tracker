def extract_id(url: str):
    old_url = url.strip().split("/")
    url_id = old_url[-1]
    return url_id

def make_url(url_id:str, url_type:str):
    url = f"https://www.ufcstats.com/{url_type}-details/" + url_id
    return url
