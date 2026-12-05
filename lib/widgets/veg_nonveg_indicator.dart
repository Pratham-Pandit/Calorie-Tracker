import 'package:flutter/material.dart';

class VegNonVegIndicator extends StatelessWidget {
  final bool isVeg;
  final double size;

  const VegNonVegIndicator({
    super.key,
    required this.isVeg,
    this.size = 16,
  });

  @override
  Widget build(BuildContext context) {
    final color = isVeg ? Colors.green.shade700 : Colors.red.shade700;

    return Tooltip(
      message: isVeg ? 'Vegetarian' : 'Non-Vegetarian',
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.18),
        decoration: BoxDecoration(
          border: Border.all(color: color, width: 1.5),
          borderRadius: BorderRadius.circular(3),
          color: Colors.white,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}