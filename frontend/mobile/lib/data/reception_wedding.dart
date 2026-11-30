import 'reception_store.dart';
import 'wedding_guests.dart';

int updateWeddingThanks(ReceptionSession desk, WeddingGuests list) {
  if (desk.weddingEventId != list.eventId) {
    throw const FormatException('축의대에 연결한 예식 명단을 찾지 못했어요.');
  }
  final confirmed = {
    for (final item in desk.entries)
      if (item.weddingGuestId != null &&
          item.checkedByTwo &&
          (item.amount ?? 0) > 0)
        item.weddingGuestId,
  };
  var added = 0;
  for (final guest in list.rows.where((guest) => guest.side == desk.side)) {
    final next = confirmed.contains(guest.id);
    if (next && !guest.giftConfirmed) added++;
    guest.giftConfirmed = next;
  }
  return added;
}
