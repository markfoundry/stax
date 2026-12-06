/// Hardcoded to match pubspec.yaml's version: field - bump both together
/// (test/app_info_test.dart fails when they drift apart).
const kAppVersion = '1.3.2';

/// The hosted privacy policy (docs/play/privacy-policy.md is its text). The
/// same link is on the Play listing; Settings > About opens it in the
/// browser, which is the browser's connection: Stax has no internet
/// permission.
const kPrivacyPolicyUrl = 'https://markfoundry.github.io/stax/privacy/';
