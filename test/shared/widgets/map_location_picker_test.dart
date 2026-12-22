import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/shared/widgets/map_location_picker.dart';
import 'package:latlong2/latlong.dart';

/// PROD-142: without zoom limits the map library clamps the zoom to ±∞, so a zoom-out pinch could take it to where
/// the library's own maths gives "not a number" — and the tile layer then failed on every redraw.
void main() {
  test('the location map keeps its zoom between 3 and 19, whatever a pinch asks for', () {
    final options = locationMapOptions(picked: const LatLng(33.3, 44.4));
    expect(options.minZoom, 3);
    expect(options.maxZoom, 19);
    expect(options.initialZoom, 15);
    final camera = MapCamera.initialCamera(options);
    expect(camera.clampZoom(double.negativeInfinity), 3, reason: 'a pinch that closes to nothing: log(0)');
    expect(camera.clampZoom(-7), 3, reason: 'below −6.7 the library\'s own zoom maths gives NaN');
    expect(camera.clampZoom(25), 19, reason: 'the map tiles stop at 19');
  });

  test('with no location yet it opens on the centre of Iraq', () {
    final options = locationMapOptions();
    expect(options.initialZoom, 6);
    expect(options.initialCenter, const LatLng(33.3152, 44.3661));
  });
}
