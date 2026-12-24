"""Upload Gold Forge's data to the website (sync-addon.bat runs this).

1. Reads the newest GoldForge.lua (the game writes it at logout or /reload).
2. Boils it down to what the My gold page shows (addon_data.summary).
3. Encrypts it with your website password, exactly like the rest of the site, so only you can read it.
4. Saves it as published/addon.json and pushes it to GitHub. The site rebuilds within a few minutes.

The first time it asks for the website password (typing is hidden), checks it against your live site and
keeps it in the .site-password file on this PC (git never uploads it). Nothing is uploaded unencrypted.
"""
import getpass
import json
import os
import subprocess
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)
import addon_data  # noqa: E402
import export  # noqa: E402

PWFILE = os.path.join(ROOT, ".site-password")   # in .gitignore; not .env, which start.bat uses for the Blizzard keys


def say(msg):
    print(msg, flush=True)


def git(*args, check=True):
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, check=check)


def site_info():
    """-> (repository 'owner/name', site url) from the git remote."""
    url = git("remote", "get-url", "origin").stdout.strip()
    repo = url.split("github.com/")[-1].removesuffix(".git").strip("/")
    owner, name = repo.split("/")
    return repo, f"https://{owner}.github.io/{name}/"


def read_password():
    if not os.path.exists(PWFILE):
        return None
    return open(PWFILE, encoding="utf-8").read().strip() or None


def save_password(pw):
    with open(PWFILE, "w", encoding="utf-8") as f:
        f.write(pw + "\n")


def password_works(pw, site_url):
    """Decrypt one small file of the live site with this password: True, False, or None (couldn't check)."""
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    import base64
    import hashlib
    try:
        with urllib.request.urlopen(site_url + "data/history/0.json", timeout=30) as r:
            obj = json.loads(r.read())
    except Exception:
        return None
    if not obj.get("enc"):
        return None
    key = hashlib.pbkdf2_hmac("sha256", pw.encode(), base64.b64decode(obj["salt"]), obj["iter"], 32)
    try:
        AESGCM(key).decrypt(base64.b64decode(obj["iv"]), base64.b64decode(obj["ct"]), None)
        return True
    except Exception:
        return False


def main():
    say("Gold Forge -> website sync")
    path = addon_data.saved_file()
    if not path:
        say("No Gold Forge data found. Play with Gold Forge on, then /reload or log out, and try again.")
        return 1
    data = addon_data.build(path)
    say("Read your Gold Forge data: %d characters, %d sales, %d purchases." % (
        len(data["characters"]), data["counts"]["sales"], data["counts"]["buys"]))

    repo, site = site_info()
    pw = read_password()
    if not pw:
        say("")
        say("The first time, type the password you use to open your website (" + site + ").")
        say("It's kept only on this PC, in the .site-password file. Nothing you type is shown.")
        for _ in range(3):
            pw = getpass.getpass("Website password: ").strip()
            ok = password_works(pw, site) if pw else False
            if ok is None:
                say("Couldn't reach your website to check it (no internet?). Try again later.")
                return 1
            if ok:
                save_password(pw)
                say("Password OK, saved on this PC.")
                break
            say("That's not the password of your website. Try again.")
        else:
            return 1

    encrypt = export.make_encryptor(pw, repo)
    text = json.dumps(encrypt(json.dumps(data, separators=(",", ":")).encode()), separators=(",", ":"))
    os.makedirs(os.path.dirname(addon_data.PUBLISHED), exist_ok=True)
    with open(addon_data.PUBLISHED, "w", encoding="utf-8") as f:
        f.write(text)

    rel = os.path.relpath(addon_data.PUBLISHED, ROOT).replace("\\", "/")
    git("add", rel)
    if not git("diff", "--cached", "--quiet", "--", rel, check=False).returncode:
        say("Nothing new since the last sync.")
        return 0
    git("commit", "-m", "Gold Forge data for the website", "--", rel)
    pull = git("pull", "--rebase", "--autostash", "-q", check=False)
    push = git("push", "-q", check=False)
    if push.returncode != 0:
        say("Saved, but couldn't upload it (no internet?). Run sync-addon.bat again later.")
        say((pull.stderr or push.stderr).strip()[:300])
        return 1
    say("Uploaded. Your website shows it on the My gold page in a few minutes: " + site + "#mygold")
    return 0


if __name__ == "__main__":
    code = main()
    sys.exit(code)
