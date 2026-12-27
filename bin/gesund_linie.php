<?php
/* Angaben fuer den Healthcheck (bin/healthcheck, gesund.php). */
return array(
    'name' => 'Chromecast 4 Lox NG',
    'bibliothek' => 'htmlauth/cc_lib.php',
    'lage' => 'cc_gesund_lage',
    'takt' => array('cron.05min'),
    'konfig' => array('chromecast-4lox-ng.cfg' => '.backup.chromecast-4lox-ng.cfg'),
);
