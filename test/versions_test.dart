import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';

void main() {
  test('compareVersions compares number by number', () {
    expect(compareVersions('1.1.0', '1.0.4'), greaterThan(0));
    expect(compareVersions('1.10.0', '1.9.2'), greaterThan(0));
    expect(compareVersions('v1.1.0', '1.1.0'), 0);
    expect(compareVersions('1.1', '1.1.0'), 0);
    expect(compareVersions('1.1.0+110', '1.1.0'), 0);
    expect(compareVersions('1.0.4', '1.1.0'), lessThan(0));
  });
}
