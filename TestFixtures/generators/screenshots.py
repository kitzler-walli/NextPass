"""Fictional vault for App Store / website screenshots (no real brand names).

    python3 TestFixtures/generators/screenshots.py TestFixtures/screenshots.kdbx

Password: demo. Requires pykeepass.
"""
import sys
from pykeepass import create_database

out = sys.argv[1] if len(sys.argv) > 1 else "TestFixtures/screenshots.kdbx"
kp = create_database(out, password="demo")
root = kp.root_group

def entry(group, title, user, pw, url, notes=None, otp=None, tags=None):
    e = kp.add_entry(group, title, user, pw, url=url, notes=notes, tags=tags)
    if otp:
        e.otp = otp
    return e

personal = kp.add_group(root, "Personal")
finance = kp.add_group(root, "Finance")
home = kp.add_group(root, "Home")
work = kp.add_group(root, "Work")
shopping = kp.add_group(root, "Shopping")

entry(personal, "Garden Club", "alex.morgan", "Tulip-Rain-48!", "https://garden-club.example.com",
      notes="Member since spring. Next meeting: first Saturday of the month.",
      otp="otpauth://totp/Garden%20Club:alex.morgan?secret=JBSWY3DPEHPK3PXP&issuer=Garden%20Club&period=30&digits=6")
entry(personal, "Book Circle", "alex.m", "Paper-Moon-2026", "https://bookcircle.example.org")
entry(personal, "Photo Gallery", "alexmorgan", "Lens#Sunset91", "https://photos.example.net",
      otp="otpauth://totp/Photo%20Gallery:alexmorgan?secret=KRSXG5CTMVRXEZLU&issuer=Photo%20Gallery&period=30&digits=6")
entry(personal, "Cooking Forum", "alex_cooks", "Basil&Thyme77", "https://cooking.example.com")
entry(personal, "Hiking Map", "alex.morgan@example.com", "Ridge-Trail-05", "https://hikingmap.example.org")
entry(finance, "Bank (Demo)", "AT00 1234 5678", "Vault-Key-8821!", "https://bank.example.com",
      otp="otpauth://totp/Bank%20Demo:alex?secret=GEZDGNBVGY3TQOJQ&issuer=Bank%20Demo&period=30&digits=6")
entry(finance, "Credit Card", "**** 4242", "Card-PIN-not-here", "https://card.example.com")
entry(finance, "Tax Office Portal", "alex.morgan", "Ledger-Spring-26", "https://tax.example.org")
entry(home, "Home Router", "admin", "Wifi-Castle-9341", "http://router.example.local",
      notes="Guest network: Morgan-Guest")
entry(home, "Smart Thermostat", "alex.morgan@example.com", "Warm-Hearth-12", "https://thermo.example.com")
entry(home, "Electricity Provider", "customer-55123", "Volt-Bright-77", "https://power.example.net")
entry(work, "Team Wiki", "a.morgan", "Notes-Desk-3030", "https://wiki.example.com")
entry(work, "Project Board", "a.morgan", "Sprint-Board-44", "https://board.example.org",
      otp="otpauth://totp/Project%20Board:a.morgan?secret=MFRGGZDFMZTWQ2LK&issuer=Project%20Board&period=30&digits=6")
entry(work, "Mail Server", "alex@example.com", "Postbox-Lime-61", "https://mail.example.com")
entry(shopping, "Bookshop", "alex.morgan", "Chapter-Nine-19", "https://bookshop.example.com")
entry(shopping, "Grocery Delivery", "alex.morgan", "Fresh-Basket-36", "https://grocery.example.net")
entry(shopping, "Bike Store", "alexm", "Pedal-Fast-2026", "https://bikes.example.org")
kp.save()
print("wrote", out)
