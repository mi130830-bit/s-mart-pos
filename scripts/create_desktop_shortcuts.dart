// ignore_for_file: avoid_print
import 'dart:io';

void main() {
  final gpsUrl = 'https://api.namecheap.work/gps';
  final shopUrl = 'https://api.namecheap.work/shop/';
  
  final desktopDirs = [
    '${Platform.environment['USERPROFILE']}\\Desktop',
    '${Platform.environment['USERPROFILE']}\\OneDrive\\Desktop',
  ];

  final iconApp = 'C:\\pos_desktop\\assets\\images\\app_icon.ico';
  final iconShell = 'C:\\Windows\\System32\\shell32.dll';

  for (final desktop in desktopDirs) {
    final dir = Directory(desktop);
    if (!dir.existsSync()) continue;

    print('Processing: $desktop');

    // 1. GPS Fleet Tracking Shortcut
    final gpsFile = File('$desktop\\ติดตามรถส่งของ GPS Realtime.url');
    final gpsContent = '[InternetShortcut]\r\n'
        'URL=$gpsUrl\r\n'
        'IconFile=$iconShell\r\n'
        'IconIndex=14\r\n';
    gpsFile.writeAsStringSync(gpsContent);
    print('  -> Created: ${gpsFile.path}');

    // 2. Web Storefront Shortcut
    final shopFile = File('$desktop\\ร้านค้าออนไลน์ ส.บริการ ท่าข้าม.url');
    final shopContent = '[InternetShortcut]\r\n'
        'URL=$shopUrl\r\n'
        '${File(iconApp).existsSync() ? 'IconFile=$iconApp\r\nIconIndex=0\r\n' : ''}';
    shopFile.writeAsStringSync(shopContent);
    print('  -> Created: ${shopFile.path}');
  }

  print('All shortcuts created successfully!');
}
