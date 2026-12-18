"""Verify the production AdMob identifiers in the packaged Android release."""
import argparse
import zipfile

APP_ID = "ca-app-pub-8756147848785001~7816014408"
INTERSTITIAL_ID = b"ca-app-pub-8756147848785001/7876930408"

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("apk")
args = parser.parse_args()
with zipfile.ZipFile(args.apk) as apk:
    manifest = apk.read("AndroidManifest.xml")
    if not any(APP_ID.encode(codec) in manifest for codec in ("utf-8", "utf-16le")):
        parser.error("Missing production AdMob app ID in AndroidManifest.xml")
    if not any(INTERSTITIAL_ID in apk.read(name) for name in apk.namelist()
               if name.startswith("classes") and name.endswith(".dex")):
        parser.error("Missing production interstitial unit ID in DEX")
print("Production AdMob identifiers verified")
