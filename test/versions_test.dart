import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/updater.dart';

void main() {
  test('compareVersions compares number by number', () {
    expect(compareVersions('1.1.0', '1.0.4'), greaterThan(0));
    expect(compareVersions('1.10.0', '1.9.2'), greaterThan(0));
    expect(compareVersions('v1.1.0', '1.1.0'), 0);
    expect(compareVersions('1.1', '1.1.0'), 0);
    expect(compareVersions('1.1.0+110', '1.1.0'), 0);
    expect(compareVersions('1.0.4', '1.1.0'), lessThan(0));
  });

  test('runningAppPath finds the bundle the executable runs from', () {
    expect(
      runningAppPath('/Applications/Polaris.app/Contents/MacOS/Polaris'),
      '/Applications/Polaris.app',
    );
    // flutter test / dart: not inside an app bundle.
    expect(runningAppPath('/usr/local/bin/dart'), isNull);
  });
}
