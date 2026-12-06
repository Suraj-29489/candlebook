import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/features/image_cropper/freeform_image_cropper_dialog.dart';

Uint8List _createSamplePng({int width = 240, int height = 160}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(244, 233, 217));
  img.fillRect(
    image,
    x1: 40,
    y1: 30,
    x2: 200,
    y2: 130,
    color: img.ColorRgb8(112, 70, 40),
  );
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  testWidgets('FreeformImageCropperDialog crops, previews, and confirms',
      (tester) async {
    final sample = _createSamplePng(width: 240, height: 160);
    CroppedImageResult? result;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await FreeformImageCropperDialog.show(
                    context,
                    imageBytes: sample,
                    filename: 'chart.png',
                  );
                },
                child: const Text('Open Cropper'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Cropper'));
    await tester.pumpAndSettle();

    expect(find.text('Crop Screenshot'), findsOneWidget);
    expect(find.text('Confirm & Insert'), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);

    // Toggle Preview and return
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(find.text('Back to Crop'), findsOneWidget);

    await tester.tap(find.text('Back to Crop'));
    await tester.pumpAndSettle();

    // Confirm cropped result
    await tester.tap(find.text('Confirm & Insert'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.bytes, isNotEmpty);
    expect(result!.width, lessThanOrEqualTo(240));
    expect(result!.height, lessThanOrEqualTo(160));
  });

  testWidgets('FreeformImageCropperDialog returns null on Cancel',
      (tester) async {
    final sample = _createSamplePng();
    CroppedImageResult? result = CroppedImageResult(
      bytes: Uint8List(0),
      width: 1,
      height: 1,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await FreeformImageCropperDialog.show(
                    context,
                    imageBytes: sample,
                  );
                },
                child: const Text('Open Cropper'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Cropper'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(result, isNull);
  });
}
