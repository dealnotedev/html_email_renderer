// The widget tests and platform comparison share these user-visible checks.
const extendedSamples =
    <String, ({List<String> visible, String label, String url})>{
      'shop_offer': (
        visible: ['Daypack', 'Bottle', 'TRAIL15'],
        label: 'Shop now',
        url: 'https://shop.example.test/gear?code=TRAIL15&ref=mail',
      ),
      'project_thread': (
        visible: ['Room 4', 'field trip', 'print proof'],
        label: 'View draft',
        url: 'https://studio.example.test/drafts/24',
      ),
      'payment_ja': (
        visible: ['お支払い完了', 'JP-503', '￥3,240'],
        label: '領収書を表示',
        url: 'https://pay.example.test/receipts/JP-503?lang=ja',
      ),
      'delivery_he': (
        visible: ['המשלוח בדרך', 'IL-0842', '16:30'],
        label: 'מעקב משלוח',
        url: 'https://post.example.test/shipments/IL-0842',
      ),
    };
