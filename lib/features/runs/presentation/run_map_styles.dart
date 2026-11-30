// Map looks for Quick Run screens (Google Maps style JSON).

/// No labels, no shop icons: just dark green land, dim roads, parks and
/// water, so the route is the brightest thing on the map.
const runDarkMapStyle = '''
[
  {"elementType": "geometry", "stylers": [{"color": "#0f2a1e"}]},
  {"elementType": "labels", "stylers": [{"visibility": "off"}]},
  {"featureType": "administrative", "stylers": [{"visibility": "off"}]},
  {"featureType": "poi", "stylers": [{"visibility": "off"}]},
  {"featureType": "poi.park", "stylers": [{"visibility": "on"}]},
  {"featureType": "poi.park", "elementType": "geometry", "stylers": [{"color": "#163f2c"}]},
  {"featureType": "poi.park", "elementType": "labels", "stylers": [{"visibility": "off"}]},
  {"featureType": "landscape.natural", "elementType": "geometry", "stylers": [{"color": "#12331f"}]},
  {"featureType": "road", "elementType": "geometry", "stylers": [{"color": "#24503b"}]},
  {"featureType": "road", "elementType": "geometry.stroke", "stylers": [{"visibility": "off"}]},
  {"featureType": "road.local", "elementType": "geometry", "stylers": [{"color": "#1f4634"}]},
  {"featureType": "transit", "stylers": [{"visibility": "off"}]},
  {"featureType": "water", "elementType": "geometry", "stylers": [{"color": "#12384a"}]}
]
''';

/// The run details map: light and calm, without shop icons, so the green
/// route stands out but streets and names still help you place it.
const runLightMapStyle = '''
[
  {"featureType": "poi", "elementType": "labels.icon", "stylers": [{"visibility": "off"}]},
  {"featureType": "poi.business", "stylers": [{"visibility": "off"}]},
  {"featureType": "transit", "elementType": "labels.icon", "stylers": [{"visibility": "off"}]},
  {"featureType": "landscape", "elementType": "geometry", "stylers": [{"color": "#eef4ee"}]},
  {"featureType": "poi.park", "elementType": "geometry", "stylers": [{"color": "#d3ebd9"}]},
  {"featureType": "water", "elementType": "geometry", "stylers": [{"color": "#cfe6f2"}]},
  {"featureType": "road", "elementType": "geometry", "stylers": [{"color": "#ffffff"}]},
  {"featureType": "road", "elementType": "labels.text.fill", "stylers": [{"color": "#6b7f74"}]}
]
''';
