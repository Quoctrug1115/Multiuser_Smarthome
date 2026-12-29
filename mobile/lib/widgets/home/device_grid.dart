import 'package:flutter/material.dart';

/// Xếp ô thiết bị thành 2 cột; màn hình hẹp hoặc chữ phóng to thì 1 cột.
List<Widget> deviceGrid(BuildContext context, List<Widget> cards) {
  final media = MediaQuery.of(context);
  final columns = media.size.width >= 370 && media.textScaler.scale(10) <= 11.5
      ? 2
      : 1;

  return [
    for (var i = 0; i < cards.length; i += columns)
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: columns == 1
            ? cards[i]
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: cards[i]),
                    const SizedBox(width: 10),
                    Expanded(
                      child: i + 1 < cards.length
                          ? cards[i + 1]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
      ),
  ];
}
