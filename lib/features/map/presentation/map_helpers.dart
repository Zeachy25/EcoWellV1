import 'package:flutter/material.dart';

IconData categoryIcon(String? category) {
  switch (category) {
    case 'park':
      return Icons.park;
    case 'mangrove':
      return Icons.water;
    case 'trail':
      return Icons.hiking;
    case 'beach':
      return Icons.beach_access;
    case 'garden':
      return Icons.local_florist;
    default:
      return Icons.nature;
  }
}
