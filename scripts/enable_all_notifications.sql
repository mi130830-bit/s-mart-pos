UPDATE system_settings SET setting_value = 'true' WHERE setting_key LIKE 'telegram_notify%';
SELECT setting_key, setting_value FROM system_settings WHERE setting_key LIKE 'telegram_notify%' ORDER BY setting_key;
