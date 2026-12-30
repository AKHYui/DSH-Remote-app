import 'package:dsh_remote_app/state/update_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('version comparison', () {
    test('normalises leading v and build/prerelease suffixes', () {
      expect(normaliseVersion('v0.3.5'), '0.3.5');
      expect(normaliseVersion('V0.3.5+20'), '0.3.5');
      expect(normaliseVersion('0.3.5-rc.1'), '0.3.5');
      expect(normaliseVersion(' 1.2.3 '), '1.2.3');
    });

    test('compares dotted numeric versions segment by segment', () {
      expect(isNewerVersion('0.3.6', '0.3.5'), isTrue);
      expect(isNewerVersion('v0.4.0', '0.3.9'), isTrue);
      expect(isNewerVersion('0.10.0', '0.9.9'), isTrue);
      expect(isNewerVersion('1.0', '0.9.9'), isTrue);
      expect(isNewerVersion('0.3.5', '0.3.5+20'), isFalse);
      expect(isNewerVersion('0.3.4', '0.3.5'), isFalse);
      expect(isNewerVersion('bad', '0.3.5'), isFalse);
    });
  });

  group('AppReleaseInfo', () {
    test('parses GitHub latest release payload', () {
      final info = AppReleaseInfo.fromJson({
        'tag_name': '0.3.6',
        'name': 'DSH Remote v0.3.6',
        'body': '修复若干问题',
        'html_url': 'https://github.com/AKHYui/DSH-Remote-app/releases/tag/0.3.6',
      });
      expect(info, isNotNull);
      expect(info!.version, '0.3.6');
      expect(info.body, '修复若干问题');
      expect(info.htmlUrl, 'https://github.com/AKHYui/DSH-Remote-app/releases/tag/0.3.6');
    });

    test('returns null when tag_name is missing', () {
      expect(AppReleaseInfo.fromJson({'name': 'empty'}), isNull);
    });
  });
}
