/// Supported business modes for KepToh POS.
enum BusinessType {
  buffetClassic(
    code: 'buffet_classic',
    label: 'บุฟเฟต์ (พนักงานเปิดโต๊ะ)',
    description: 'เปิดโต๊ะ เลือกแพ็กเกจบุฟเฟต์ นับหัว และคิดเงินตามโต๊ะ',
  ),
  buffetQr(
    code: 'buffet_qr',
    label: 'บุฟเฟต์ + สแกน QR สั่งอาหาร',
    description: 'เปิดโต๊ะบุฟเฟต์ พร้อมรองรับลูกค้าสแกน QR สั่งอาหารที่โต๊ะ',
  ),
  drinkStall(
    code: 'drink_stall',
    label: 'ร้านน้ำ / กาแฟ / ขายหน้าร้าน',
    description: 'ขายหน้าร้านแบบเร็ว ปรับแต่งท็อปปิ้ง/ความหวาน และออกเลขคิว',
  ),
  generalPos(
    code: 'general_pos',
    label: 'ร้านอาหารตามสั่ง / POS ทั่วไป',
    description: 'ขายหน้าร้านพร้อมตัวเลือกปรับแต่งเมนู และเปิดใช้ระบบโต๊ะได้',
  );

  new({required this.code, required this.label, required this.description});

  final String code;
  final String label;
  final String description;

  static BusinessType fromCode(String? code) => switch (code) {
    'buffet_classic' => BusinessType.buffetClassic,
    'buffet_qr' => BusinessType.buffetQr,
    'drink_stall' => BusinessType.drinkStall,
    'general_pos' => BusinessType.generalPos,
    _ => BusinessType.buffetClassic,
  };
}
