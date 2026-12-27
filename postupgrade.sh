#!/bin/sh

# Bash script which is executed in case of an update (if this plugin is already
# installed on the system). This script is executed as very last step (*AFTER*
# postinstall) and can be for example used to save back or convert saved
# userfiles from /tmp back to the system. Use with caution and remember, that
# all systems may be different!
#
# Exit code must be 0 if executed successfull. 
# Exit code 1 gives a warning but continues installation.
# Exit code 2 cancels installation.
#
# Will be executed as user "loxberry".
#
# You can use all vars from /etc/environment in this script.
#
# We add 5 additional arguments when executing this script:
# command <TEMPFOLDER> <NAME> <FOLDER> <VERSION> <BASEFOLDER>
#
# For logging, print to STDOUT. You can use the following tags for showing
# different colorized information during plugin installation:
#
# <OK> This was ok!"
# <INFO> This is just for your information."
# <WARNING> This is a warning!"
# <ERROR> This is an error!"
# <FAIL> This is a fail!"

# To use important variables from command line use the following code:
# [upgrade_daten] Argumente des Installers festhalten und den Baustein laden; am Ende raeumt er den Stand
# [upgrade_daten] fuer den Abbruchfall ab.
UPGD_ORDNER="$3"; UPGD_WURZEL="$5"
[ -f "$(dirname "$0")/upgrade_daten.sh" ] && . "$(dirname "$0")/upgrade_daten.sh"

COMMAND=$0    # Zero argument is shell command
PTEMPDIR=$1   # First argument is temp folder during install
PSHNAME=$2    # Second argument is Plugin-Name for scipts etc.
PDIR=$3       # Third argument is Plugin installation folder
# Rueckfall, falls sudo die Umgebung ausgeraeumt hat (env_reset).
# Das fuenfte Argument ist das Wurzelverzeichnis und traegt immer.
LBHOMEDIR="${LBHOMEDIR:-$5}"
LBPCONFIG="${LBPCONFIG:-$5/config/plugins}"
LBPLOG="${LBPLOG:-$5/log/plugins}"
LBPBIN="${LBPBIN:-$5/bin/plugins}"
LBPHTML="${LBPHTML:-$5/webfrontend/html/plugins}"
LBPTEMPL="${LBPTEMPL:-$5/templates/plugins}"
LBPSBIN="${LBPSBIN:-$5/sbin/plugins}"
LBPCGI="${LBPCGI:-$5/webfrontend/htmlauth/plugins}"
# sudo -n -u loxberry setzt die Umgebung zurueck - ohne diesen
# Rueckfall zeigte $LBPDATA ins Nichts und der Pfad auf /<ordner>.
LBPDATA="${LBPDATA:-$5/data/plugins}"
PVERSION=$4   # Forth argument is Plugin version
#LBHOMEDIR=$5 # Comes from /etc/environment now. Fifth argument is
              # Base folder of LoxBerry

# Combine them with /etc/environment
PCGI=$LBPCGI/$PDIR
PHTML=$LBPHTML/$PDIR
PTEMPL=$LBPTEMPL/$PDIR
PDATA=$LBPDATA/$PDIR
PLOG=$LBPLOG/$PDIR # Note! This is stored on a Ramdisk now!
PCONFIG=$LBPCONFIG/$PDIR
PSBIN=$LBPSBIN/$PDIR
PBIN=$LBPBIN/$PDIR

# ---------- Die LoxBerry-Wurzel, geprueft (seit 1.3.12) ----------
# Aus dem fuenften Argument des Installers, sonst LBHOMEDIR, sonst vom
# eigenen Ablageort aufwaerts - und nur, wenn dort config/plugins,
# data/plugins UND config/system/general.json liegen (Regeln/06, Muster 1
# der Nachlese). Bis 1.3.11 lief dieses Skript ohne beides gegen Pfade ab
# "/" und meldete am Ende Erfolg; mit $5 auf einem fremden Baum legte
# preupgrade.sh dort Marke und Sicherung an (in WSL gemessen 25.09.2026,
# Pruefung-Chromecast4lox-1.3.12, Faelle S1 bis S5). Ohne Wurzel: <WARNING>,
# nichts tun, Rueckgabe 1.
cc_wurzel_suchen() {
    cc_v=$(cd "$(dirname "$(readlink -f "$0")")" 2>/dev/null && pwd -P)
    cc_i=0
    while [ -n "$cc_v" ] && [ "$cc_v" != "/" ] && [ "$cc_i" -lt 8 ]; do
        if [ -d "$cc_v/config/plugins" ] && [ -d "$cc_v/data/plugins" ] \
           && [ -f "$cc_v/config/system/general.json" ]; then
            echo "$cc_v"
            return 0
        fi
        cc_v=$(dirname "$cc_v")
        cc_i=$((cc_i + 1))
    done
    return 1
}
CC_BASE="${5:-}"
[ -n "$CC_BASE" ] || CC_BASE="${LBHOMEDIR:-}"
[ -n "$CC_BASE" ] || CC_BASE=$(cc_wurzel_suchen) || CC_BASE=""
if [ -z "$CC_BASE" ] || [ ! -d "$CC_BASE/config/plugins" ] \
   || [ ! -d "$CC_BASE/data/plugins" ] \
   || [ ! -f "$CC_BASE/config/system/general.json" ]; then
    echo "<WARNING> Keine LoxBerry-Wurzel erkannt: '${CC_BASE:-leer}' traegt nicht"
    echo "<WARNING> config/plugins, data/plugins und config/system/general.json."
    echo "<WARNING> $(basename "$0") hat nichts getan."
    exit 1
fi
LBHOMEDIR="$CC_BASE"
CC_PFOLDER="${3:-chromecast-4lox-ng}"
PDIR="$CC_PFOLDER"
PBIN="$CC_BASE/bin/plugins/$CC_PFOLDER"
ARGV6=$6 # Full path to temporary installation folder


# ---------- Steht alles in der Kopie? ----------
# Nennt jede Datei aus $1, die in $2 fehlt oder byteweise abweicht; leer
# heisst: alles da und gleich. Ein fehlendes $1 hat nichts, was fehlen
# koennte. Die Wirkung wird geprueft, nicht der Rueckgabewert allein
# (Hausregeln, Abschnitt 2; Bauart GardenaSmartSystem 1.2.10 preupgrade.sh).
cc_abweichend() {
    [ -d "$1" ] || return 0
    ( cd "$1" && find . -type f | while IFS= read -r cc_f; do
          cmp -s "$cc_f" "$2/$cc_f" || printf '%s ' "${cc_f#./}"
      done ) 2>/dev/null || echo "(nicht lesbar: $1)"
}

# ---------- Hat eine Einstellungsdatei Inhalt? ----------
# Dieselbe Funktion wie in preupgrade.sh und postinstall.sh (seit 1.3.13, I3):
# lesbar, mit Abschnitt [CONFIG] und einem Aktionstoken, und die Datei endet
# mit einem Zeilenende.
cc_cfg_inhalt() {
    [ -f "$1" ] && [ -r "$1" ] || return 1
    grep -q '^\[CONFIG\]' "$1" 2>/dev/null || return 1
    grep -Eq "^[[:space:]]*aktionstoken[[:space:]]*=[[:space:]]*[\"']?[^[:space:]\"']" "$1" 2>/dev/null || return 1
    [ "$(tail -c 1 "$1" 2>/dev/null | od -An -tx1 | tr -d ' \n')" = "0a" ]
}

# Zurueckspielen - aber nur, wenn im Quellordner ueberhaupt etwas liegt.
#
# 'cp -r ordner/*' bei leerem Ordner laesst die Shell das Sternchen woertlich
# stehen, und cp meldet "cannot stat '.../*': No such file or directory".
# Das bricht das Skript zwar nicht ab (kein set -e), aber im
# Installationsprotokoll steht eine Fehlermeldung, die niemand deuten kann -
# und die den Blick auf echte Fehler verstellt.
#
# Rueckgabewert 0 heisst: nichts zu tun, oder jede Datei steht byteweise am
# Ziel. Davon haengt ab, ob die Sicherung unten weggeraeumt wird.
zurueck() {
    quelle=$1
    ziel=$2
    zweck=$3
    if [ ! -d "$quelle" ]; then
        echo "<INFO> $zweck: nichts gesichert (Ordner fehlt) - uebersprungen."
        return 0
    fi
    if [ -z "$(ls -A "$quelle" 2>/dev/null)" ]; then
        echo "<INFO> $zweck: nichts gesichert (Ordner leer) - uebersprungen."
        return 0
    fi
    mkdir -p "$ziel" 2>/dev/null
    if cp -v -r "$quelle"/. "$ziel"/ && [ -z "$(cc_abweichend "$quelle" "$ziel")" ]; then
        echo "<OK> $zweck zurueckgespielt."
        return 0
    fi
    echo "<WARNING> $zweck liess sich nicht vollstaendig zurueckspielen."
    return 1
}

# Die Sicherung liegt seit dem 10.08.2026 unter data/ statt unter /tmp.
#
# Nebenbei behoben: die alten Pfade trugen ein zusaetzliches /$PDIR am Ende,
# weil 'cp -r quelle/ ziel' das Quellverzeichnis MIT anlegt. Jetzt sichert
# preupgrade mit 'cp -a quelle/. ziel/' den Inhalt - ohne die Zwischenebene.
SICHER="$LBHOMEDIR/data/plugins/$PDIR.upgrade_sicherung"
CC_MARKE="$LBHOMEDIR/data/plugins/$PDIR.upgrade_laeuft"

# Nur eine Sicherung aus DIESEM Vorgang wird eingespielt (seit 1.3.13, I6;
# Entscheidung 1): ihre Datei "vorgang" traegt den Zeitpunkt aus der Marke,
# die preupgrade.sh eben angelegt hat. Stimmt er nicht - oder fehlt eines von
# beiden -, stammt sie aus einem frueheren Vorgang und geht nach .alt.
if [ -d "$SICHER" ]; then
    CC_V_SICH=$(head -c 32 "$SICHER/vorgang" 2>/dev/null)
    CC_V_MARKE=$(head -c 32 "$CC_MARKE" 2>/dev/null)
    if [ -z "$CC_V_SICH" ] || [ "$CC_V_SICH" != "$CC_V_MARKE" ]; then
        rm -rf "${SICHER:?}.alt" 2>/dev/null
        if mv -T "$SICHER" "$SICHER.alt" 2>/dev/null; then
            echo "<WARNING> Die Sicherung $SICHER stammt nicht aus dieser Aktualisierung und wird"
            echo "<WARNING> NICHT eingespielt; sie liegt jetzt unter $SICHER.alt."
        else
            echo "<WARNING> Die Sicherung $SICHER stammt nicht aus dieser Aktualisierung und wird"
            echo "<WARNING> NICHT eingespielt; sie liess sich nicht beiseitelegen."
        fi
    fi
fi

CC_ZURUECK_OK=1
# Nur eine Konfiguration MIT Inhalt kommt zurueck (seit 1.3.13, I3). Bis
# 1.3.12 kopierte dieser Schritt eine kaputte Sicherung ueber die eben aus der
# Zweitschrift geheilte Konfiguration (in WSL gemessen 30.09.2026,
# Installer-Befund 3: abgeschnitten, leer, fremd - danach kein Token).
if [ -d "$SICHER/config" ] && ! cc_cfg_inhalt "$SICHER/config/chromecast-4lox-ng.cfg"; then
    echo "<WARNING> Die gesicherte Konfiguration traegt kein vollstaendiges Aktionstoken und"
    echo "<WARNING> wird NICHT zurueckgespielt; es bleibt der Stand aus postinstall.sh."
else
    zurueck "$SICHER/config" "$LBHOMEDIR/config/plugins/$PDIR" "Konfiguration" || CC_ZURUECK_OK=0
fi
# Das Protokoll nicht: es uebersteht das Upgrade an Ort und Stelle (siehe
# preupgrade.sh). Zurueckkopiert ueberschrieb es die neuen Zeilen. Die
# Sicherungsarchive (files) auch nicht mehr: der Ordner wird im Code nicht
# benutzt (seit 1.3.13).

# 1.3.0: zwei Schluessel heissen anders - themenpraefix -> mqtt_topic,
# mqtt -> mqtt_ein. Die zurueckgespielte Konfiguration traegt noch die alten
# Namen; gelesen werden nur die neuen, und ein fehlender Schluessel faellt
# still auf die Vorgabe zurueck. Wirkung ohne diese Uebernahme: ein geaendertes
# Praefix ginge verloren, und ein abgeschaltetes MQTT (mqtt=0) waere nach dem
# Upgrade wieder EIN, weil mqtt_ein fehlt und '1' vorgegeben ist.
#
# Nur setzen, wenn der NEUE Schluessel fehlt - damit ist der Lauf wiederholbar
# und ueberschreibt nie eine bereits umgestellte Konfiguration. Das Muster ist
# an ^ verankert: ohne den Anker traefe 'mqtt=' auch 'mqtt_topic='.
#
# Diese Uebernahme darf weg, sobald keine Anlage mehr von 1.2.x kommt.
CCCFG="$LBHOMEDIR/config/plugins/$PDIR/chromecast-4lox-ng.cfg"
if [ -f "$CCCFG" ]; then
    for paar in "themenpraefix mqtt_topic" "mqtt mqtt_ein"; do
        alt=${paar%% *}; neu=${paar##* }
        if ! grep -q "^${neu}=" "$CCCFG" && grep -q "^${alt}=" "$CCCFG"; then
            sed -i "s/^${alt}=/${neu}=/" "$CCCFG" \
                && echo "<OK> Konfiguration: ${alt} heisst jetzt ${neu}."
        fi
    done
fi

# Fremdbefund C3 (1.3.24; Regeln/05, Regeln/06 "chmod nach jeder Wiederherstellung"): Konfiguration und
# Zweitschrift tragen Aktions- und Sprechtoken - 0600. cp -r erhaelt die 0644 der Archivdatei, die der Installer
# eben kopiert hat, und sed -i erhaelt die Rechte (Pruefbericht, probe_c3.sh in WSL: nach einem Update 0644). Dazu
# die Optionsdateien der Befehlsbruecke mit dem Broker-Kennwort (Datei 0600, Ordner 0700), wenn es sie gibt - ohne
# Symlinks. Nach einem Update ist data/ ohnehin leer; die Bruecke schreibt sie selbst so.
cc_rechte_600() {
    for cc_f in "$LBHOMEDIR/config/plugins/$PDIR/chromecast-4lox-ng.cfg" \
                "$LBHOMEDIR/config/plugins/$PDIR.backup.chromecast-4lox-ng.cfg"; do
        [ -f "$cc_f" ] && [ ! -L "$cc_f" ] && chmod 600 "$cc_f" 2>/dev/null
    done
    cc_o="$LBHOMEDIR/data/plugins/$PDIR/befehle/mosquitto"
    if [ -d "$cc_o" ] && [ ! -L "$cc_o" ]; then
        chmod 700 "$cc_o" 2>/dev/null
        for cc_f in "$cc_o/mosquitto_sub" "$cc_o/mosquitto_pub"; do
            [ -f "$cc_f" ] && [ ! -L "$cc_f" ] && chmod 600 "$cc_f" 2>/dev/null
        done
    fi
    return 0
}
cc_rechte_600

# Gruppe 6b / MQTT (1.3.24, Entwurf cc 3.4, Hausherr 22.10.2026 Punkt 1; Bauart WOLF ISM NG 3.1.12): eine
# Konfiguration bis 1.3.23 kennt die drei Haken der Befehle nicht. Der alte Befehlsweg <praefix>/<Geraet>/cmd/...
# wirkte dort ohne Haken - er gilt weiter (befehle_cmd_ein=1), damit bestehende Loxone-Projekte nichts merken. Die
# beiden Haken der Befehlsbruecke kommen ab Werk aus dazu. Eingefuegt VOR aktionstoken= (aktionstoken bleibt der
# letzte Schluessel - daran erkennen die Hakenskripte eine abgeschnittene Datei), nur was fehlt, VOR postroot.sh (es
# startet den Dienst, der den Haken liest). Danach wieder 0600 (sed -i). Scheitert es (gekuerzte Datei ohne Zeile
# aktionstoken=), vervollstaendigten Dienst und Oberflaeche spaeter mit der Vorgabe 0 - der alte Weg ist dann aus,
# und das steht hier.
if [ -f "$CCCFG" ]; then
    for cc_kv in "befehle_mqtt_ein=0" "befehle_mqtt_steuern=0" "befehle_cmd_ein=1"; do
        cc_k=${cc_kv%%=*}
        if ! grep -Eq "^[[:space:]]*${cc_k}[[:space:]]*=" "$CCCFG"; then
            if grep -q '^aktionstoken=' "$CCCFG" && sed -i "/^aktionstoken=/i ${cc_kv}" "$CCCFG" \
               && grep -q "^${cc_kv}\$" "$CCCFG"; then
                echo "<INFO> Konfiguration ergaenzt: ${cc_kv}"
            elif [ "$cc_k" = "befehle_cmd_ein" ]; then
                echo "<WARNING> Konfiguration nicht ergaenzt (${cc_kv}): der alte Befehlsweg ist damit aus - nutzt"
                echo "<WARNING> das Loxone-Projekt <praefix>/<Geraet>/cmd/..., im Reiter MQTT den Haken"
                echo "<WARNING> \"Alten Befehlsweg annehmen\" einschalten."
            else
                echo "<WARNING> Konfiguration nicht ergaenzt (${cc_kv}) - es gilt die Vorgabe 0."
            fi
        fi
    done
    cc_rechte_600
fi

# Eigentuemer nur nachsehen und sagen. Dieses Skript laeuft als Benutzer
# loxberry, NICHT als root: plugininstall.pl ruft es mit
# "sudo -n -u loxberry" auf (Regeln/06). Bis 1.3.9 stand hier ein
# "chown -R loxberry:loxberry" mit dem Kommentar "laeuft als root" - als
# loxberry aendert das keinen Eigentuemer, und die Meldung "Eigentuemer
# auf loxberry gesetzt" kam trotzdem.
CC_WER_UID=$(id -u 2>/dev/null)
CC_FREMD=$(find "$LBHOMEDIR/config/plugins/$PDIR" "$LBHOMEDIR/log/plugins/$PDIR" \
                "$LBHOMEDIR/data/plugins/$PDIR" \
                ! -uid "$CC_WER_UID" 2>/dev/null | head -3)
if [ -n "$CC_FREMD" ]; then
    echo "<INFO> Diese Dateien gehoeren nicht $(id -un 2>/dev/null):"
    echo "$CC_FREMD" | sed 's/^/<INFO>   /'
    echo "<INFO> Der Dienst und die Oberflaeche laufen als loxberry und koennten sie nicht schreiben."
fi

# Weggeraeumt wird die Sicherung erst, wenn sie nachweislich zurueck ist.
# Bis 1.3.10 fiel sie ohne Bedingung - auch wenn das Zurueckspielen
# gescheitert war (in WSL gemessen 18.09.2026, Fall p1: volle Platte beim
# Zurueckspielen, danach war die Sicherung weg und die Einstellungen die
# Vorgabe). Bleibt sie liegen, legt preupgrade.sh sie beim naechsten Update
# beiseite (.alt) - eingespielt wird sie dann nicht mehr (seit 1.3.13, I6).
if [ "$CC_ZURUECK_OK" = 1 ]; then
    echo "<INFO> Remove backup folder"
    rm -rf "$SICHER"
else
    echo "<WARNING> Die Sicherung bleibt liegen, weil nicht alles zurueckgespielt wurde:"
    echo "<WARNING>   $SICHER"
    echo "<WARNING> Die Einstellungen lassen sich von dort von Hand zurueckkopieren;"
    echo "<WARNING> ein erneutes Update legt sie beiseite und spielt sie nicht ein."
fi

# --- Chromecast 4 Lox NG ---------------------------------------------------
# Ausfuehrbar machen. Ohne das startet der Daemon beim Systemstart nicht.
chmod 755 "$PBIN"/chromecast4lox_ng-server.py "$PBIN"/cc_discover.py 2>/dev/null
# Die JSON-Dateien sind Daten, keine Programme, und tragen keine Geheimnisse:
# 0644 (Verbesserungsbau 30.09.2026, a2). Bis 1.3.14 kamen sie aus dem Archiv
# mit 0755. Die Konfiguration (Aktionstoken, Sprechtoken) setzt der Rechteblock
# unten (cc_rechte_600) auf 0600 - Fremdbefund E3, 1.3.24: bis 1.3.23 stand hier,
# sie "bleiben 0600"; das setzte keines der Hakenskripte.
chmod 644 "$PBIN"/cc_themen.json "$PBIN"/cc_vorgaben.json 2>/dev/null

# Pruefen, ob die Python-Abhaengigkeit wirklich da ist. dpkg/apt sollte sie
# eingerichtet haben; schlaegt das fehl, laeuft der Dienst nicht und der
# Benutzer soll das hier lesen und nicht erst im Protokoll suchen.
if python3 -c "import pychromecast" >/dev/null 2>&1; then
    echo "<OK> pychromecast ist vorhanden."
else
    echo "<WARNING> pychromecast fehlt. Bitte nachinstallieren:"
    echo "<WARNING>   sudo apt-get install -y python3-pychromecast"
fi

if python3 -c "import paho.mqtt.client" >/dev/null 2>&1; then
    echo "<OK> paho-mqtt ist vorhanden."
else
    echo "<WARNING> paho-mqtt fehlt. Bitte nachinstallieren:"
    echo "<WARNING>   sudo apt-get install -y python3-paho-mqtt"
fi

# ---------- Erstanleitung nur ohne eingerichtete Geraete (seit 1.3.12) ----------
# Entschieden am 24.09.2026 (AUFTRAG_postinstall-hinweis): die Anleitung zur
# Ersteinrichtung nur, wenn nach dem Zurueckspielen keine eingerichtete
# Konfiguration vorliegt - entschieden nach Inhalt, hier: stehen Geraete in
# den Einstellungen? Bis 1.3.11 riet jede Aktualisierung zur Geraetesuche
# (in WSL gemessen 25.09.2026, Faelle I3/I5).
if grep -Eq '^[[:space:]]*geraete[[:space:]]*=[[:space:]]*[^[:space:]]' "$CCCFG" 2>/dev/null; then
    echo "<OK> Einstellungen uebernommen - es sind Geraete eingerichtet."
    # b1 (Verbesserungsbau 30.09.2026): eine alte Kommaliste aus 1.3.12 ist seit
    # 1.3.13 EIN Geraet ("Bad, Kueche"). Fragen, nicht aendern - ein Name darf
    # ein Komma tragen. Die Liste steht mit ";" auf einer Zeile.
    CC_KOMMA=$(grep -E '^[[:space:]]*geraete[[:space:]]*=' "$CCCFG" 2>/dev/null | head -1 \
        | cut -d= -f2- | sed 's/^[[:space:]]*"//; s/"[[:space:]]*$//' | tr ';' '\n' | grep ',' | head -5)
    if [ -n "$CC_KOMMA" ]; then
        echo "<WARNING> Die Geraeteliste enthaelt einen Namen mit Komma:"
        echo "$CC_KOMMA" | sed 's/^[[:space:]]*/<WARNING>   /'
        echo "<WARNING> Seit 1.3.13 trennt ein Komma keine Geraete mehr. Sind es mehrere Lautsprecher,"
        echo "<WARNING> bitte im Reiter Einstellungen einen je Zeile eintragen und speichern."
    fi
else
    echo "<INFO> Naechster Schritt: Reiter Test -> Chromecasts im Netz suchen,"
    echo "<INFO> dann die gefundenen Namen im Reiter Einstellungen eintragen."
fi

# Exit with Status 0
# [upgrade_daten] Alles ist zurueckgespielt: den Stand fuer den Abbruchfall abraeumen.
if command -v upgrade_daten_fertig >/dev/null 2>&1; then upgrade_daten_fertig "$UPGD_ORDNER" "$UPGD_WURZEL"; fi
exit 0
