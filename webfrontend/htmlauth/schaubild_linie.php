<?php
/** Schaubild der Linie: was gezeigt und bedient wird. Zeichnen, Pruefen und Senden macht schaubild.php. */
require_once __DIR__ . '/cc_lib.php';
if (PHP_SAPI !== 'cli' && realpath((string) $_SERVER['SCRIPT_FILENAME']) === realpath(__FILE__)) { http_response_code(403); exit; }

if (!function_exists('cc_schaubild')) {

function cc_schaubild()
{
    $c = cc_config_read();
    list(, , $zu) = cc_dienst_herz($c);
    $zu = is_array($zu) ? $zu : array();
    $takt = max(2, (int) cc_cfg($c, 'intervall', '10'));
    $stand = array();
    foreach (isset($zu['geraete_stand']) && is_array($zu['geraete_stand']) ? $zu['geraete_stand'] : array() as $g) {
        if (is_array($g) && isset($g['name'])) { $stand[(string) $g['name']] = $g; }
    }
    $gemeldet = array();
    foreach (isset($zu['audio']['zonen']) && is_array($zu['audio']['zonen']) ? $zu['audio']['zonen'] : array() as $z) {
        if (is_array($z) && isset($z['ziel'], $z['nr'])) { $gemeldet[(string) $z['ziel']][] = $z; }
    }
    $zonen = array();
    foreach (cc_zonen($c) as $z) { $zonen[$z['ziel']][] = $z['nr'] . ' · ' . $z['name']; }
    $quellen = array('0' => cc_t('BILD.QUELLE_AUS'));
    foreach (cc_quellen($c) as $nr => $q) { $quellen[(string) $nr] = $nr . ' · ' . $q['name']; }
    $lagen = array('PLAYING' => array('an', 'BILD.LAEUFT'), 'BUFFERING' => array('an', 'BILD.LAEDT'), 'PAUSED' => array('warn', 'BILD.PAUSE'), 'IDLE' => array('aus', 'BILD.NICHTS'));
    $max = (int) cc_cfg($c, 'lautstaerke_max', '100');
    $geraete = cc_geraete($c);
    $n = count($geraete);
    $karten = array();
    $regler = array();
    $schon = array();
    foreach ($geraete as $name) {
        $thema = cc_thema($name);
        $kennung = cc_befehl_kennung($thema);
        $g = isset($stand[$name]) ? $stand[$name] : null;
        $da = $g !== null && !empty($g['online']);
        $laut = $da && isset($g['laut']) && is_int($g['laut']) && $g['laut'] >= 0 ? $g['laut'] : null;
        $st = $g !== null && isset($g['state']) ? (string) $g['state'] : '';
        if ($g === null) { $lage = array('weg', 'BILD.UNBEKANNT'); }
        elseif (!$da) { $lage = array('fehler', 'BILD.STUMM'); }
        else { $lage = isset($lagen[$st]) ? $lagen[$st] : array('aus', 'BILD.UNBEKANNT'); }
        $werte = array();
        if (isset($zonen[$name])) { $werte[] = array(cc_t('BILD.ZONE'), implode(', ', $zonen[$name])); }
        $quelle = null;
        if (isset($gemeldet[$name])) {
            $z = $gemeldet[$name][0];
            if ($da && isset($z['quelle']) && is_int($z['quelle'])) {
                $quelle = (string) $z['quelle'];
                $werte[] = array(cc_t('BILD.QUELLE'), isset($quellen[$quelle]) ? $quellen[$quelle] : $quelle);
            }
            $m = isset($z['mitglieder']) && is_array($z['mitglieder']) ? array_filter($z['mitglieder'], 'is_string') : array();
            if ($m) { $werte[] = array(cc_t('BILD.MITGLIEDER'), implode(', ', $m)); }
        }
        $werte[] = array(cc_t('BILD.LOXONE'), cc_cfg($c, 'mqtt_topic', 'chromecast4lox') . '/' . $thema);
        $k = array('name' => $name, 'lage' => $lage[0], 'text' => cc_t($lage[1]), 'werte' => $werte, 'regler' => array());
        if ($laut !== null) { $k['anteil'] = $laut; $k['anteil_text'] = sprintf(cc_t('BILD.LAUT'), $laut); }
        if (!isset($schon[$kennung])) {
            $schon[$kennung] = 1;
            $t = array('geraet' => $kennung);
            $regler[] = array('id' => 'laut_' . $kennung, 'befehl' => '{geraet}/volume', 'teile' => $t, 'name' => cc_t('BILD.R_LAUT'), 'wert' => $laut, 'anfang' => min(30, $max), 'einheit' => '%', 'max' => $max, 'rueckmeldung' => $takt <= 10);
            $k['regler'][] = 'laut_' . $kennung;
            if ($n <= 8 && count($quellen) > 1) {
                $regler[] = array('id' => 'quelle_' . $kennung, 'befehl' => '{geraet}/quelle', 'teile' => $t, 'name' => cc_t('BILD.QUELLE'), 'wert' => $quelle, 'werte' => $quellen, 'rueckmeldung' => false);
                $k['regler'][] = 'quelle_' . $kennung;
            }
            if ($n <= 3) {
                foreach (array('play' => 'BILD.R_WEITER', 'pause' => 'BILD.R_PAUSE') as $b => $s) {
                    $regler[] = array('id' => $b . '_' . $kennung, 'befehl' => '{geraet}/' . $b, 'teile' => $t, 'name' => cc_t($s), 'rueckmeldung' => false);
                    $k['regler'][] = $b . '_' . $kennung;
                }
            }
        }
        $karten[] = $k;
    }
    $grenze = (int) cc_cfg($c, 'sprechen_stunde', '60');
    $b = cc_sprechen_bremse_lesen();
    $zahl = count($b['stunde']);
    $teile = array(
        array('art' => 'karten', 'id' => 'wiedergabe', 'titel' => cc_t('BILD.T_WIEDERGABE'), 'text' => cc_schaubild_grenzen($c), 'karten' => $karten, 'leer' => cc_t('BILD.LEER')),
        array('art' => 'ring', 'id' => 'ansagen', 'titel' => cc_t('BILD.T_ANSAGEN'), 'text' => cc_t('BILD.X_ANSAGEN'), 'leer' => cc_t('BILD.X_ANSAGEN'), 'ringe' => array(
            array('name' => cc_t('BILD.STUNDE'), 'wert' => $zahl, 'min' => 0, 'max' => max(1, $grenze), 'stellen' => 0, 'einheit' => '', 'unter' => sprintf(cc_t('BILD.HOECHSTENS'), $grenze),
                'art' => $zahl >= $grenze ? 'schlecht' : ($zahl >= 0.8 * $grenze ? 'warn' : 'gut')))));
    if ((string) cc_cfg($c, 'sperre_ein', '0') === '1') {
        $s = cc_loxsperre_lesen();
        $regler[] = array('id' => 'sperre', 'befehl' => 'sperre', 'name' => cc_t('BILD.R_SPERRE'), 'wert' => $s['bekannt'] ? (string) $s['gesperrt'] : null, 'hilfe' => cc_t('BILD.H_SPERRE'));
    }
    return array('stand' => isset($zu['zeit']) && (int) $zu['zeit'] > 0 ? (int) $zu['zeit'] : null, 'alt_ab' => max(60, 3 * $takt),
        'hinweis' => (string) cc_cfg($c, 'enabled', '1') === '0' ? cc_t('BILD.ANGEHALTEN') : '', 'teile' => $teile, 'regler' => $regler);
}

function cc_schaubild_grenzen(array $c)
{
    $s = sprintf(cc_t('BILD.X_WIEDERGABE'), (int) cc_cfg($c, 'lautstaerke_max', '100'));
    $von = trim((string) cc_cfg($c, 'ruhe_von', ''));
    $bis = trim((string) cc_cfg($c, 'ruhe_bis', ''));
    return $von !== '' && $bis !== '' ? $s . ' ' . sprintf(cc_t('BILD.X_RUHE'), $von, $bis, (int) cc_cfg($c, 'ruhe_max', '30')) : $s;
}

/** Die Tabelle der Befehlsbruecke mit der Oberflaeche als Absender; die Quelle als Auswahl der eingetragenen Quellen. */
function cc_schaubild_befehle()
{
    $z = require cc_paths()['bindir'] . '/befehle_zuordnung.php';
    if (!is_array($z) || empty($z['befehle'])) { return array(); }
    $z['befehle']['{geraet}/quelle'] = array('art' => 'auswahl', 'werte' => array_map('strval', array_merge(array(0), array_keys(cc_quellen(cc_config_read()))))) + $z['befehle']['{geraet}/quelle'];
    foreach (array('{geraet}/volume' => 'volume', '{geraet}/quelle' => 'quelle', '{geraet}/play' => 'play', '{geraet}/pause' => 'pause', 'sperre' => 'sperre') as $id => $b) {
        $z['befehle'][$id]['eingreifend'] = false;
        $z['befehle'][$id]['tun'] = function ($w, $t) use ($b) {
            list($ok, $grund) = cc_befehl_bruecke($b === 'sperre' ? 'server' : (string) $t['geraet'], $b, $b === 'play' || $b === 'pause' ? '1' : (string) $w, 'oberflaeche');
            return array($ok, $grund === '' ? '' : cc_sprechen_grund_text($grund));
        };
    }
    return $z;
}

function cc_schaubild_sperre($befehl, $wert)
{
    if (cc_upgrade_laeuft()) { return cc_sprechen_grund_text('AKTUALISIERUNG'); }
    if (in_array(cc_config_zustand(), array('unlesbar', 'leer', 'gekuerzt'), true)) { return cc_sprechen_grund_text('KONFIGURATION'); }
    list($herz, , $zu) = cc_dienst_herz(cc_config_read());
    if (!$herz) { return cc_sprechen_grund_text('DIENST_LAEUFT_NICHT'); }
    return empty($zu['befehl_eingang']) ? cc_sprechen_grund_text('DIENST_OHNE_SPRECHEN') : '';
}

function cc_schaubild_speichern($block)
{
    $c = cc_config_read();
    $c['schaubild_takt'] = (string) $block['takt'];
    $c['schaubild_steuern'] = (string) $block['steuern'];
    return cc_config_write($c) ? true : cc_t('TEXT.F_SCHREIBEN') . ' ' . basename(cc_paths()['config']);
}

}
return array(
    't' => 'cc_t',
    'titel' => 'Chromecast 4 Lox NG',
    'bild' => 'cc_schaubild',
    'cfg' => function () { $c = cc_config_read(); return array('schaubild' => array('takt' => cc_cfg($c, 'schaubild_takt', '10'), 'steuern' => cc_cfg($c, 'schaubild_steuern', '0'))); },
    'speichern' => 'cc_schaubild_speichern',
    'befehle' => 'cc_schaubild_befehle',
    'sperre' => 'cc_schaubild_sperre',
);
