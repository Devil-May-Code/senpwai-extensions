import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:senpwai/extensions/js/extension_manifest.dart';

import 'support/harness.dart';

// What Senpwai checks before an extension's first call, for every extension
// in the repository.
void main() {
  final ids = extensionIds();

  test('the repository has extensions', () => expect(ids, isNotEmpty));

  for (final id in ids) {
    group(id, () {
      test('has a manifest Senpwai accepts', () {
        final manifest = ExtensionManifest.fromJson(readManifestJson(id));
        expect(manifest.id, id);
      });

      test('icon and color follow the repository protocol', () {
        final json = readManifestJson(id);
        if (json['icon'] case final String icon) {
          final file = File('${repoRoot.path}/$id/$icon');
          expect(icon, endsWith('.png'));
          expect(file.existsSync(), isTrue, reason: '$icon is missing');
          // PNG signature.
          expect(file.readAsBytesSync().take(8), [
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
          ]);
        }
        if (json['color'] != null) {
          expect(json['color'], matches(RegExp(r'^#[0-9A-Fa-f]{6}$')));
        }
      });

      test('registers every declared source', () {
        final extension = loadExtension(id, site: FixtureSite());
        for (final source in extension.manifest.sources) {
          final required = source.capabilities.contains(torrentSearchCapability)
              ? requiredTorrentOperations
              : requiredSourceOperations;
          expect(extension.operations(source.id), containsAll(required));
        }
      });
    });
  }
}
