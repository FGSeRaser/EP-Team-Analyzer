#!/usr/bin/env python3
"""
Passt das von `flutter create` erzeugte Android-Projekt an:
  - Internet-Berechtigung (für Heldenbilder)
  - App-Name "E&P Analyzer"
  - Link-Öffnen für url_launcher (Android 11+)
Autor: FGSeRaser – https://github.com/FGSeRaser
"""
import re
from pathlib import Path

m = Path("android/app/src/main/AndroidManifest.xml")
xml = m.read_text(encoding="utf-8")

if "android.permission.INTERNET" not in xml:
    xml = re.sub(r"(<manifest[^>]*>)",
                 r'\1\n    <uses-permission android:name="android.permission.INTERNET"/>', xml, count=1)
# Updates aus der App heraus installieren (Android fragt trotzdem jedes Mal nach)
if "REQUEST_INSTALL_PACKAGES" not in xml:
    xml = re.sub(r"(<manifest[^>]*>)",
                 r'\1\n    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>', xml, count=1)

xml = re.sub(r'android:label="[^"]*"', 'android:label="E&amp;P Analyzer"', xml, count=1)

# Overlay über Empires & Puzzles (Blase)
for recht in ["android.permission.SYSTEM_ALERT_WINDOW", "android.permission.FOREGROUND_SERVICE",
              "android.permission.FOREGROUND_SERVICE_SPECIAL_USE"]:
    if recht not in xml:
        xml = re.sub(r"(<manifest[^>]*>)", r'\1\n    <uses-permission android:name="' + recht + '"/>', xml, count=1)
if "OverlayService" not in xml:
    xml = xml.replace("</application>", """    <service android:name="flutter.overlay.window.flutter_overlay_window.OverlayService"
            android:exported="false"
            android:foregroundServiceType="specialUse">
            <property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"
                android:value="Blase des E&amp;P Analyzers über dem Spiel (vom Nutzer gestartet)"/>
        </service>
    </application>""", 1)
# Empires & Puzzles starten dürfen (Paket-Sichtbarkeit ab Android 11)
spiel = '<package android:name="com.smallgiantgames.empires"/>'
if spiel not in xml:
    if "<queries>" in xml:
        xml = xml.replace("<queries>", "<queries>\n        " + spiel, 1)
    else:
        xml = xml.replace("</manifest>", "    <queries>\n        " + spiel + "\n    </queries>\n</manifest>")

link_intent = ('<intent>\n            <action android:name="android.intent.action.VIEW"/>\n'
               '            <data android:scheme="https"/>\n        </intent>')
if 'android:scheme="https"' not in xml:
    if "<queries>" in xml:
        xml = xml.replace("<queries>", "<queries>\n        " + link_intent, 1)
    else:
        xml = xml.replace("</manifest>", "    <queries>\n        " + link_intent + "\n    </queries>\n</manifest>")

# Startbildschirm-Widgets (breit 4×2, klein 2×2)
if "EpWidgetBreit" not in xml:
    xml = xml.replace("</application>", """    <receiver android:name=".EpWidgetBreit" android:exported="false" android:label="E&amp;P Analyzer – breit">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE"/>
            </intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/ep_widget_breit"/>
        </receiver>
        <receiver android:name=".EpWidgetKlein" android:exported="false" android:label="E&amp;P Analyzer – klein">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE"/>
            </intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/ep_widget_klein"/>
        </receiver>
    </application>""", 1)

# Blase automatisch mit Empires starten (Bedienungshilfe-Dienst, vom Nutzer einzuschalten)
if "SpielWaechter" not in xml:
    xml = xml.replace("</application>", """    <service android:name=".SpielWaechter"
            android:exported="false"
            android:label="E&amp;P Analyzer – Blase mit Empires starten"
            android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE">
            <intent-filter>
                <action android:name="android.accessibilityservice.AccessibilityService"/>
            </intent-filter>
            <meta-data android:name="android.accessibilityservice"
                android:resource="@xml/spiel_waechter"/>
        </service>
    </application>""", 1)

m.write_text(xml, encoding="utf-8")
print("AndroidManifest angepasst.")

# Kotlin-Dienst + XML + Text dazukopieren
import shutil as _sh  # noqa: E402
_ziel = Path("android/app/src/main/kotlin/de/fgseraser/ep_team_analyzer")
_ziel.mkdir(parents=True, exist_ok=True)
_sh.copy("android-extra/kotlin/SpielWaechter.kt", _ziel / "SpielWaechter.kt")
_sh.copy("android-extra/kotlin/EpWidgets.kt", _ziel / "EpWidgets.kt")
_lay = Path("android/app/src/main/res/layout")
_lay.mkdir(parents=True, exist_ok=True)
_sh.copy("android-extra/res/layout/ep_widget.xml", _lay / "ep_widget.xml")
_xml = Path("android/app/src/main/res/xml")
_xml.mkdir(parents=True, exist_ok=True)
_sh.copy("android-extra/res/xml/spiel_waechter.xml", _xml / "spiel_waechter.xml")
_sh.copy("android-extra/res/xml/ep_widget_breit.xml", _xml / "ep_widget_breit.xml")
_sh.copy("android-extra/res/xml/ep_widget_klein.xml", _xml / "ep_widget_klein.xml")
_werte = Path("android/app/src/main/res/values")
_werte.mkdir(parents=True, exist_ok=True)
(_werte / "spiel_waechter.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="ep_widget_info">Nächster 5★-Held, Events und Geschenkcodes aus dem E&amp;P Analyzer</string>
    <string name="spiel_waechter_info">Blendet die E&amp;P-Analyzer-Blase ein, sobald du Empires &amp; Puzzles öffnest. Der Dienst sieht, ob Empires &amp; Puzzles gerade geöffnet ist. Nur wenn du in der Blase „Automatisch erkennen“ startest, macht er Bildschirmfotos, damit die App Helden erkennt – alles bleibt auf dem Handy. Er tippt nie etwas an.</string>
</resources>
""", encoding="utf-8")
print("Spiel-Wächter (Blase mit Empires starten) eingebaut.")

# ML Kit Texterkennung: optionale Sprachmodelle (Chinesisch, Japanisch …) sind nicht
# eingebunden – R8 soll beim Release-Build nicht darüber stolpern.
# Das Flutter-Gradle-Plugin liest android/app/proguard-rules.pro automatisch ein.
regeln = Path("android/app/proguard-rules.pro")
inhalt = regeln.read_text(encoding="utf-8") if regeln.exists() else ""
if "mlkit" not in inhalt:
    inhalt += """
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
-keep class com.google.mlkit.** { *; }
"""
    regeln.write_text(inhalt, encoding="utf-8")
    print("ProGuard-Regeln für ML Kit angelegt.")

# App-Icon (aus tools/icon_bauen.py) in alle Auflösungen kopieren + adaptives Icon für Android 8+
import shutil  # noqa: E402

res = Path("android/app/src/main/res")
quelle = Path("android-icon")
if quelle.exists():
    for ordner in quelle.iterdir():
        if ordner.is_dir():
            ziel = res / ordner.name
            ziel.mkdir(parents=True, exist_ok=True)
            for datei in ordner.iterdir():
                shutil.copy(datei, ziel / datei.name)
    adaptiv = res / "mipmap-anydpi-v26"
    adaptiv.mkdir(parents=True, exist_ok=True)
    xml_icon = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
"""
    (adaptiv / "ic_launcher.xml").write_text(xml_icon, encoding="utf-8")
    (adaptiv / "ic_launcher_round.xml").write_text(xml_icon, encoding="utf-8")
    werte = res / "values"
    werte.mkdir(parents=True, exist_ok=True)
    (werte / "ic_launcher_background.xml").write_text(
        """<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#16224E</color>
</resources>
""", encoding="utf-8")
    m = Path("android/app/src/main/AndroidManifest.xml")
    xml = m.read_text(encoding="utf-8")
    if "android:roundIcon" not in xml:
        xml = xml.replace('android:icon="@mipmap/ic_launcher"',
                          'android:icon="@mipmap/ic_launcher"\n        android:roundIcon="@mipmap/ic_launcher_round"', 1)
        m.write_text(xml, encoding="utf-8")
    print("App-Icon eingebaut.")

# Feste Signatur: jede APK mit android-signatur/debug.keystore signieren,
# damit Updates über die installierte App gehen (sonst "App nicht installiert")
kts = Path("android/app/build.gradle.kts")
groovy = Path("android/app/build.gradle")
if kts.exists():
    g = kts.read_text(encoding="utf-8")
    if "festeSignatur" not in g:
        block = """    signingConfigs {
        create("festeSignatur") {
            storeFile = file("../../android-signatur/debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

    buildTypes {"""
        g = g.replace("    buildTypes {", block, 1)
        g = g.replace('signingConfig = signingConfigs.getByName("debug")',
                      'signingConfig = signingConfigs.getByName("festeSignatur")')
        kts.write_text(g, encoding="utf-8")
    print("Signatur fest eingestellt (build.gradle.kts).")
elif groovy.exists():
    g = groovy.read_text(encoding="utf-8")
    if "festeSignatur" not in g:
        block = """    signingConfigs {
        festeSignatur {
            storeFile file("../../android-signatur/debug.keystore")
            storePassword "android"
            keyAlias "androiddebugkey"
            keyPassword "android"
        }
    }

    buildTypes {"""
        g = g.replace("    buildTypes {", block, 1)
        g = g.replace("signingConfig signingConfigs.debug", "signingConfig signingConfigs.festeSignatur")
        groovy.write_text(g, encoding="utf-8")
    print("Signatur fest eingestellt (build.gradle).")
