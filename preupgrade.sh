#!/bin/sh

# Bash script which is executed in case of an update (if this plugin is already
# installed on the system). This script is executed as very first step (*BEFORE*
# preinstall.sh) and can be used e.g. to save existing configfiles to /tmp 
# during installation. Use with caution and remember, that all systems may be
# different!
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
# [upgrade_daten] Argumente des Installers festhalten - unten sichert der gemeinsame Baustein
# [upgrade_daten] upgrade_daten.sh (neben diesem Skript) den ganzen Datenordner.
UPGD_ORDNER="$3"; UPGD_WURZEL="$5"
[ -f "$(dirname "$0")/upgrade_daten.sh" ] || { echo "<FAIL> Der Baustein upgrade_daten.sh fehlt neben $(basename "$0") - das Paket ist unvollstaendig, nichts angefasst."; exit 2; }
# [upgrade_daten] Einstellungen und Dienstmerker festhalten; nach einem abgebrochenen Update zuerst dessen Stand herstellen.
. "$(dirname "$0")/upgrade_daten.sh" && upgrade_daten_anfang "$UPGD_ORDNER" "$UPGD_WURZEL" "$(dirname "$0")"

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

# Wurzel und Ordner fuer die Bloecke unten - aus den Argumenten des
# Installers, die Umgebung nur als Rueckfall.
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
    exit 2
fi
LBHOMEDIR="$CC_BASE"
CC_PFOLDER="${3:-chromecast-4lox-ng}"
# 05.11.2026: ein Ordnername mit "/" oder "." waere ein Pfad hinaus (dieselbe Formel wie MGiSmart und Govee).
case "$CC_PFOLDER" in
    ''|.|..|*/*) echo "<FAIL> Unbrauchbarer Ordnername '$CC_PFOLDER' - nichts angefasst."; exit 2 ;;
esac
PDIR="$CC_PFOLDER"
PBIN="$CC_BASE/bin/plugins/$CC_PFOLDER"

# ---------- Prozesse des Dienstes finden und beenden ----------
# Ein Treffer hat GENAU zwei Argumente: einen python-Interpreter und den
# vollen Dienstpfad DIESES Plugins ($1). Dazu muss der Prozess dem Benutzer
# mit der Nummer $2 gehoeren. Ein Editor oder "tail" auf die Datei, eine
# Suche mit dem Namen im Muster, der Selbsttest mit "--themen" und der
# Dienst eines anderen Plugin-Ordners treffen damit nicht. "pgrep -f" traf
# jede Befehlszeile, in der die Zeichenkette irgendwo vorkam.
cc_dienste_finden() {
    for cc_d in /proc/[0-9]*; do
        grep -qaF "chromecast4lox_ng-server.py" "$cc_d/cmdline" 2>/dev/null || continue
        [ "$(stat -c %u "$cc_d" 2>/dev/null)" = "$2" ] || continue
        cc_n=0
        cc_treffer=0
        while IFS= read -r cc_arg; do
            cc_n=$((cc_n + 1))
            if [ "$cc_n" = 1 ]; then
                case "${cc_arg##*/}" in
                    python|python3|python3.*) ;;
                    *) break ;;
                esac
            elif [ "$cc_n" = 2 ] && [ "$cc_arg" = "$1" ]; then
                cc_treffer=1
            fi
        done <<CC_ARGUMENTE
$(tr '\0' '\n' < "$cc_d/cmdline" 2>/dev/null)
CC_ARGUMENTE
        if [ "$cc_treffer" = 1 ] && [ "$cc_n" = 2 ]; then
            echo "${cc_d#/proc/}"
        fi
    done
}

# Beendet alle Treffer mit Geduld: TERM, bis zu zehn Sekunden warten, dann
# KILL fuer den Rest. Danach wird NEU gesucht, nicht angenommen.
# Ergebnis: CC_GEFUNDEN (Zahl der Treffer) und CC_UEBRIG (leer, wenn
# hinterher keiner mehr laeuft, sonst die Nummern).
cc_dienste_beenden() {
    CC_GEFUNDEN=0
    CC_UEBRIG=""
    cc_pids=$(cc_dienste_finden "$1" "$2")
    for cc_p in $cc_pids; do
        CC_GEFUNDEN=$((CC_GEFUNDEN + 1))
    done
    [ -n "$cc_pids" ] || return 0
    kill $cc_pids 2>/dev/null
    cc_i=0
    while [ $cc_i -lt 20 ]; do
        cc_lebt=0
        for cc_p in $cc_pids; do
            kill -0 "$cc_p" 2>/dev/null && cc_lebt=1
        done
        [ "$cc_lebt" = 0 ] && break
        sleep 0.5
        cc_i=$((cc_i + 1))
    done
    cc_rest=$(cc_dienste_finden "$1" "$2")
    if [ -n "$cc_rest" ]; then
        kill -9 $cc_rest 2>/dev/null
        sleep 1
        cc_rest=$(cc_dienste_finden "$1" "$2")
    fi
    for cc_p in $cc_rest; do
        CC_UEBRIG="$CC_UEBRIG $cc_p"
    done
}

# ---------- Hat eine Einstellungsdatei Inhalt? ----------
# "Inhalt" heisst: lesbar, mit Abschnitt [CONFIG] und einem Aktionstoken, und
# die Datei endet mit einem Zeilenende. cc_config_write() (cc_lib.php)
# schreibt aktionstoken als LETZTEN Schluessel (Reihenfolge aus
# bin/cc_vorgaben.json) und jede Zeile mit "\n"; eine abgeschnittene Datei
# verliert damit zuerst genau diese Zeile oder ihr Ende. Die Groesse sagt
# darueber nichts: eine abgeschnittene Datei und die mitgelieferte Vorgabe
# sind nicht leer (in WSL gemessen 18.09.2026,
# Pruefung-Chromecast4lox-1.3.11, Faelle c1-c3).
cc_cfg_inhalt() {
    [ -f "$1" ] && [ -r "$1" ] || return 1
    grep -q '^\[CONFIG\]' "$1" 2>/dev/null || return 1
    grep -Eq "^[[:space:]]*aktionstoken[[:space:]]*=[[:space:]]*[\"']?[^[:space:]\"']" "$1" 2>/dev/null || return 1
    [ "$(tail -c 1 "$1" 2>/dev/null | od -An -tx1 | tr -d ' \n')" = "0a" ]
}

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

# ---------- Marke "Aktualisierung laeuft" ----------
# Als Erstes, vor jedem anderen Schritt. Der Installer legt die Cron-Datei
# neu an, lange bevor postroot.sh den Dienst startet (am Geraet an der
# Einspeisebremse gemessen: fast eine Minute, Regeln/06). Lief
# cron.05min in dieser Luecke, fand er keine PID-Datei - purge_installation
# loescht sie mit data/plugins/<ordner>/ - und startete den Dienst mit der
# mitgelieferten Vorgabe-Konfiguration (in WSL nachgestellt am 17.09.2026).
# cron.05min startet nicht, solange die Marke juenger als eine Stunde ist;
# postroot.sh entfernt sie. Sie liegt NEBEN dem Datenordner, sonst
# loeschte purge_installation sie mit.
CC_MARKE="$CC_BASE/data/plugins/$CC_PFOLDER.upgrade_laeuft"
mkdir -p "$CC_BASE/data/plugins" 2>/dev/null
date +%s > "$CC_MARKE" 2>/dev/null
if [ -s "$CC_MARKE" ]; then
    echo "<OK> Dienststart durch den Waechter bis zum Ende der Installation gesperrt."
else
    # 05.11.2026: ohne Marke haelt die Installation das Update fuer eine Neuinstallation und legt die Einstellungen beiseite; bis hierher nur eine Warnung.
    rm -f "$CC_MARKE" 2>/dev/null
    echo "<FAIL> Die Marke $CC_MARKE liess sich nicht anlegen - die Aktualisierung wird abgebrochen,"
    echo "<FAIL> die bisherige Fassung bleibt unveraendert installiert."
    exit 2
fi
# ---------- Update-Schutz (05.11.2026, Bauart Govee 0.9.34) ----------
# plugininstall.pl bricht nur bei Rueckgabewert >1 vor purge_installation ab. Die Kopie entsteht als <Ziel>.neu.<pid>, traegt 0600,
# BEVOR Inhalt hineinkommt, wird mit cmp verglichen und erst dann per mv an ihren Platz gestellt: eine heile Sicherung bleibt heil.
ZS_FEHL=""
zs_hinlegen() {   # $1 Quelle, $2 Ziel
    [ -d "$2" ] && return 1
    zs_neu="$2.neu.$$"
    rm -f "$zs_neu" 2>/dev/null
    if ( : > "$zs_neu" ) 2>/dev/null && chmod 600 "$zs_neu" 2>/dev/null \
       && cp "$1" "$zs_neu" 2>/dev/null && cmp -s "$1" "$zs_neu" \
       && mv -f "$zs_neu" "$2" 2>/dev/null; then
        return 0
    fi
    rm -f "$zs_neu" 2>/dev/null
    return 1
}
zs_schluss() {   # Fehlschlag gesammelt: Marke weg, Abbruch vor purge_installation
    [ -n "$ZS_FEHL" ] || return 0
    echo "<FAIL> Nicht gesichert:$ZS_FEHL - die Aktualisierung wird abgebrochen, damit der Purge die Originale nicht loescht."
    echo "<FAIL> Die bisherige Fassung bleibt installiert. Bitte Platz und Rechte unter config/plugins und data/plugins pruefen."
    rm -f "$CC_MARKE" 2>/dev/null
    exit 2
}

# Gruppe 6b / MQTT (1.3.24, Entwurf cc 3.5): die Befehlsbruecke anhalten. Die Marke liegt schon (oben) - der Waechter
# in cron.05min startet sie bis postroot.sh nicht neu; es ist dieselbe Marke, die befehlsbruecke.sh liest. Bis 1.3.23
# gab es keine Bruecke (dann fehlt die Datei, und es geschieht nichts).
CC_BBSH="$CC_BASE/bin/plugins/$CC_PFOLDER/befehlsbruecke.sh"
if [ -f "$CC_BBSH" ]; then
    echo "<INFO> Befehlsbruecke: $(timeout 40 bash "$CC_BBSH" stop 2>&1 | head -n 1)"
fi

echo "<INFO> Command is: $COMMAND"
echo "<INFO> Temporary folder is: $PTEMPDIR"
echo "<INFO> (Short) Name is: $PSHNAME"
echo "<INFO> Installation folder is: $PDIR"
echo "<INFO> Plugin version is: $PVERSION"
echo "<INFO> Plugin CGI folder is: $PCGI"
echo "<INFO> Plugin HTML folder is: $PHTML"
echo "<INFO> Plugin Template folder is: $PTEMPL"
echo "<INFO> Plugin Data folder is: $PDATA"
echo "<INFO> Plugin Log folder (on RAMDISK!) is: $PLOG"
echo "<INFO> Plugin CONFIG folder is: $PCONFIG"

# ---------- Den laufenden Dienst anhalten ----------
# Bis 1.3.9 lief der alte Dienst durch das ganze Upgrade weiter. Seine
# PID-Datei loescht purge_installation mit dem Datenordner; danach sah ihn
# niemand mehr: der Waechter startete einen zweiten, postroot.sh beendete
# nur einen, und der alte lief bis zum Neustart des Rechners weiter (in WSL
# nachgestellt am 17.09.2026: zwei Dienste auf demselben UDP-Port). Dieses
# Skript laeuft als loxberry und beendet nur Prozesse von loxberry.
CC_UID=$(id -u loxberry 2>/dev/null)
if [ -z "$CC_UID" ]; then
    echo "<WARNING> Benutzer loxberry nicht gefunden - der Dienst wird nicht angehalten."
else
    cc_dienste_beenden "$CC_BASE/bin/plugins/$CC_PFOLDER/chromecast4lox_ng-server.py" "$CC_UID"
    if [ -n "$CC_UEBRIG" ]; then
        echo "<WARNING> Der Dienst laesst sich nicht anhalten (PID$CC_UEBRIG)."
    elif [ "$CC_GEFUNDEN" != 0 ]; then
        echo "<OK> Dienst angehalten ($CC_GEFUNDEN Prozess(e))."
    else
        echo "<INFO> Es lief kein Dienst."
    fi
fi
rm -f "$CC_BASE/data/plugins/$CC_PFOLDER/dienst.pid" 2>/dev/null

# Der Sicherungsordner liegt unter data/, NICHT unter /tmp.
#
# /tmp ist auf dem LoxBerry eine Ramdisk: bricht die Installation ab oder
# startet der Rechner dazwischen neu, ist die Sicherung weg - und mit ihr die
# Sicherungsarchive, die hier ausdruecklich mitgerettet werden. Ausserdem ist
# /tmp fuer jeden lesbar. Geaendert am 10.08.2026.
# Die Sicherung liegt NEBEN dem Ordner, nicht darin. Gemessen an
# sbin/plugininstall.pl (Zweig master, 23.08.2026): der Installer ruft
# &purge_installation nicht nur beim Deinstallieren, sondern auch im
# Upgrade-Zweig (:886), und deren Rumpf loescht ohne jede Bedingung
# (:1629 ff.) config/plugins/<x>/, bin/plugins/<x>/, data/plugins/<x>/,
# templates/plugins/<x>/ und beide webfrontend/-Ordner. Eine Sicherung IN
# data/plugins/<x>/ wird also von genau dem Schritt vernichtet, den sie
# ueberdauern soll. Der Punkt im Namen ist der ganze Unterschied:
# "rm -rf .../<x>/" trifft den Nachbarn "<x>.upgrade_sicherung" nicht.
SICHER="$LBHOMEDIR/data/plugins/$PDIR.upgrade_sicherung"

# Seit 1.3.13 (I6, Entscheidung 1 vom 29.09.2026): eine Sicherung aus einem
# FRUEHEREN Vorgang wird zuerst beiseitegelegt (<name>.alt), bevor die neue
# entsteht - bei einem Upgrade wird nie ein Bestand aus einem frueheren
# Vorgang eingespielt. Bis 1.3.12 blieb sie "unangetastet" stehen, wenn keine
# neue entstehen konnte, und postupgrade.sh spielte sie ohne Herkunftspruefung
# zurueck (Installer-Befund 6). Nach einem abgebrochenen Update haelt die
# Zweitschrift neben dem Konfigordner die Einstellungen; postinstall.sh holt
# sie von dort.
#
# Die neue Sicherung entsteht in $SICHER.neu, jede Datei wird byteweise
# geprueft, dann kommt sie an ihren Platz ("mv -T" schiebt nie IN ein
# vorhandenes Verzeichnis). Sie traegt den Zeitpunkt aus der Marke
# (Datei "vorgang"); postupgrade.sh spielt nur zurueck, was aus DIESEM
# Vorgang stammt.
#
# Gesichert wird nur eine Konfiguration MIT Inhalt (seit 1.3.13, I3;
# cc_cfg_inhalt oben). Bis 1.3.12 kam auch eine abgeschnittene, leere oder
# fremde Datei in die Sicherung ("<OK> ... gesichert"), und postupgrade.sh
# kopierte sie ueber die eben aus der Zweitschrift geheilte Konfiguration:
# Aktionstoken und Geraete waren weg (in WSL gemessen 30.09.2026,
# Installer-Befund 3). Die Sicherungsarchive unter webfrontend/html/.../files
# werden nicht mehr gesichert: der Ordner wird im Code nicht benutzt.
CC_NEU="$SICHER.neu"
CC_QCFG="$LBHOMEDIR/config/plugins/$PDIR"

if [ -e "$SICHER" ] || [ -L "$SICHER" ]; then
    rm -rf "${SICHER:?}.alt" 2>/dev/null
    if mv -T "$SICHER" "$SICHER.alt" 2>/dev/null; then
        echo "<INFO> Eine Sicherung aus einem frueheren Vorgang wurde beiseitegelegt und wird nicht eingespielt: $SICHER.alt"
    else
        rm -rf "${SICHER:?}" 2>/dev/null
        echo "<WARNING> Eine Sicherung aus einem frueheren Vorgang liess sich nicht beiseitelegen und wurde entfernt: $SICHER"
    fi
fi

echo "<INFO> Creating backup folder for upgrading $SICHER"
rm -rf "$CC_NEU" 2>/dev/null
mkdir -p "$CC_NEU/config" 2>/dev/null
chmod 0700 "$CC_NEU" 2>/dev/null
CC_OK=1
CC_GRUND=""

echo "<INFO> Backing up existing config files"
if [ ! -d "$CC_QCFG" ]; then
    CC_OK=0
    CC_GRUND="$CC_GRUND keine Konfiguration unter $CC_QCFG;"
elif ! cc_cfg_inhalt "$CC_QCFG/chromecast-4lox-ng.cfg"; then
    CC_OK=0
    CC_GRUND="$CC_GRUND die Einstellungen tragen kein vollstaendiges Aktionstoken (leer, abgeschnitten oder fremd) - sie werden nicht gesichert, die Zweitschrift bleibt massgeblich;"
else
    cp -a "$CC_QCFG/." "$CC_NEU/config/" 2>/dev/null \
        || { CC_OK=0; CC_GRUND="$CC_GRUND Konfiguration: cp Rueckgabewert $?;"; ZS_FEHL="$ZS_FEHL Konfiguration"; }
    CC_ABW=$(cc_abweichend "$CC_QCFG" "$CC_NEU/config")
    [ -z "$CC_ABW" ] || { CC_OK=0; CC_GRUND="$CC_GRUND nicht in der Sicherung: $CC_ABW;"; ZS_FEHL="$ZS_FEHL Konfiguration"; }
fi

# Das Protokoll wird nicht gesichert: purge_installation loescht
# log/plugins/<ordner>/ beim Upgrade nicht, nur beim Deinstallieren
# (Regeln/06). Bis 1.3.9 spielte postupgrade.sh die Sicherung zurueck und
# ueberschrieb damit jede Zeile, die waehrend der Installation dazukam (in
# WSL nachgestellt am 17.09.2026).

if [ "$CC_OK" = 1 ]; then
    if ! cat "$CC_MARKE" > "$CC_NEU/vorgang" 2>/dev/null || [ ! -s "$CC_NEU/vorgang" ]; then
        CC_OK=0
        CC_GRUND="$CC_GRUND der Zeitpunkt des Vorgangs liess sich nicht vermerken;"
        ZS_FEHL="$ZS_FEHL Update-Sicherung"
    fi
fi

if [ "$CC_OK" = 1 ] && mv -T "$CC_NEU" "$SICHER" 2>/dev/null; then
    rm -rf "${SICHER:?}.alt" 2>/dev/null
    echo "<OK> Einstellungen gesichert: $SICHER"
else
    rm -rf "$CC_NEU" 2>/dev/null
    [ "$CC_OK" = 1 ] && ZS_FEHL="$ZS_FEHL Update-Sicherung"
    [ "$CC_OK" = 1 ] && CC_GRUND="$CC_GRUND die neue Sicherung liess sich nicht an ihren Platz bringen (Platz und Rechte in $LBHOMEDIR/data/plugins pruefen);"
    echo "<WARNING> Die Einstellungen wurden NICHT gesichert:$CC_GRUND"
fi

# Exit with Status 0

# ==== NETZ-EINSTELLUNGEN-UPDATE (automatisch eingefuegt, nicht doppeln) ====
# Zweitschrift NEBEN den Konfigurationsordner, zusaetzlich zur bisherigen
# Sicherung. Grund: der Installer kopiert config/* aus dem Archiv ueber
# config/plugins/<ordner> (plugininstall.pl Zeile 899, cp -r ohne -n) und
# ueberschreibt dabei die Datei des Nutzers. Bisher haing die Rettung allein
# an postupgrade.sh. Laeuft das aus irgendeinem Grund nicht durch, greift
# jetzt postinstall.sh auf diese Zweitschrift zu - sie liegt ausserhalb des
# ueberschriebenen Ordners und wird vom Installer nicht angefasst.
NETZ_BASE="${5:-$LBHOMEDIR}"
NETZ_PDIR="${3:-chromecast-4lox-ng}"
NETZ_CFG="$NETZ_BASE/config/plugins/$NETZ_PDIR"
NETZ_ZWEIT="$NETZ_BASE/config/plugins/$NETZ_PDIR.backup.chromecast-4lox-ng.cfg"
# Nach INHALT entscheiden, nicht nach Groesse (cc_cfg_inhalt oben). Bis
# 1.3.10 stand hier "[ -s ]": eine abgeschnittene Datei und die
# mitgelieferte Vorgabe verdraengten die heile Zweitschrift (Faelle c1-c3),
# und die Erfolgsmeldung kam auch ohne Kopie.
if cc_cfg_inhalt "$NETZ_CFG/chromecast-4lox-ng.cfg"; then
    # Erst eine Nebendatei, dann umbenennen: "cp -p" auf die Zweitschrift
    # kappte sie, bevor die neue stand (Fall c5: nach einem Abbruch beim
    # Schreiben blieb eine Zweitschrift mit 0 Byte).
    if zs_hinlegen "$NETZ_CFG/chromecast-4lox-ng.cfg" "$NETZ_ZWEIT"; then
        echo "<INFO> Zweitschrift der Einstellungen angelegt."
    else
        rm -f "$NETZ_ZWEIT.neu" 2>/dev/null
        echo "<WARNING> Die Zweitschrift der Einstellungen liess sich nicht anlegen;"
        ZS_FEHL="$ZS_FEHL chromecast-4lox-ng.cfg"
        echo "<WARNING> eine vorhandene bleibt unveraendert: $NETZ_ZWEIT"
    fi
elif [ -f "$NETZ_ZWEIT" ]; then
    echo "<WARNING> Die Einstellungen fehlen oder tragen kein vollstaendiges Aktionstoken -"
    echo "<WARNING> die vorhandene Zweitschrift bleibt unveraendert: $NETZ_ZWEIT"
else
    echo "<INFO> Keine Einstellungen mit Aktionstoken vorhanden - keine Zweitschrift angelegt."
fi

zs_schluss
# befehle/ ueberlebt das Update bewusst nicht: die Befehlsbruecke legt den Ordner samt Optionsdatei beim
# Start neu an (Regeln/06, Entscheidung des Hausherrn 15.11.2026). Alles andere im Datenordner traegt der
# Baustein unten ueber das Update.
UPGD_OHNE="befehle"
# [upgrade_daten] Gemeinsamer Baustein (Werkzeuge/gemeinsam/upgrade_daten.sh): den ganzen Datenordner
# [upgrade_daten] neben den Ordner sichern; misslingt das, bricht die Aktualisierung mit Rueckgabe 2 ab.
if [ -f "$(dirname "$0")/upgrade_daten.sh" ] && . "$(dirname "$0")/upgrade_daten.sh"; then
    upgrade_daten_sichern "$UPGD_ORDNER" "$UPGD_WURZEL" || exit 2
else
    echo "<FAIL> Der Baustein upgrade_daten.sh fehlt neben $(basename "$0") - die Aktualisierung wird abgebrochen,"
    echo "<FAIL> die bisherige Fassung bleibt installiert."
    exit 2
fi
exit 0
