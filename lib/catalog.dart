class ProductOption {
  const ProductOption(this.label, this.price);

  final String label;
  final int? price;

  factory ProductOption.fromJson(Map<String, dynamic> json) =>
      ProductOption(json['label'] as String, json['price'] as int?);

  Map<String, dynamic> toJson() => {'label': label, 'price': price};
}

enum Category {
  classics('Classic Cakes', 'cat-classic.jpg', 'Cakes by the pound'),
  custom('Custom Cakes', 'cat-custom.jpg', 'Made for your occasion'),
  cookies('Cookies', 'cat-cookies.jpg', 'Three signature flavours'),
  brownies('Brownies', 'cat-brownies.jpg', 'Chocolate brownies by the box'),
  specials('Desserts', 'cat-specials.jpg', 'Sundaes and dessert tubs'),
  gifts('Gifts', 'cat-gifts.jpg', 'Baked gifts for sweet occasions'),
  favourites('Best Sellers', 'banner2.jpg', 'A few bakery favourites'),
  monthly('Monthly Drop', 'banana-bread.jpg', 'This month at the bakery');

  const Category(this.title, this.photo, this.subtitle);

  final String title;
  final String photo;
  final String subtitle;
}

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.options,
    this.photo = '',
    this.uploadedPhoto,
    this.stock,
    this.featured = false,
    this.seasonal = false,
    this.customQuote = false,
    this.sundae = false,
    this.fondant = false,
    this.active = true,
  });

  final String id;
  final String name;
  final Category category;
  final String description;
  final String photo;
  final String? uploadedPhoto;
  final int? stock;
  final List<ProductOption> options;
  final bool featured;
  final bool seasonal;
  final bool customQuote;
  final bool sundae;
  final bool fondant;
  final bool active;

  bool get soldOut => stock == 0;
  int? get startingPrice {
    final prices = options.map((option) => option.price).whereType<int>();
    return prices.isEmpty ? null : prices.reduce((a, b) => a < b ? a : b);
  }

  factory Product.fromJson(Map<String, dynamic> json) => Product(
    id: json['id'] as String,
    name: json['name'] as String,
    category: Category.values.byName(json['category'] as String),
    description: json['description'] as String,
    photo: json['photo'] as String,
    uploadedPhoto: json['uploadedPhoto'] as String?,
    stock: json['stock'] as int?,
    options: (json['options'] as List)
        .map((option) => ProductOption.fromJson(option as Map<String, dynamic>))
        .toList(),
    featured: json['featured'] == true,
    seasonal: json['seasonal'] == true,
    customQuote: json['customQuote'] == true,
    sundae: json['sundae'] == true,
    fondant: json['fondant'] == true,
    active: json['active'] != false,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category.name,
    'description': description,
    'photo': photo,
    'uploadedPhoto': uploadedPhoto,
    'stock': stock,
    'options': options.map((item) => item.toJson()).toList(),
    'featured': featured,
    'seasonal': seasonal,
    'customQuote': customQuote,
    'sundae': sundae,
    'fondant': fondant,
    'active': active,
  };

  Product withStock(int? remaining) =>
      Product.fromJson({...toJson(), 'stock': remaining});
}

String money(int value) {
  final digits = value.abs().toString();
  final groups = <String>[];
  for (var end = digits.length; end > 0; end -= 3) {
    groups.insert(0, digits.substring(end < 3 ? 0 : end - 3, end));
  }
  return 'Rs ${value < 0 ? '-' : ''}${groups.join(',')}';
}

Product classic(
  String id,
  String name,
  String photo,
  int one,
  int two, {
  bool featured = false,
  bool seasonal = false,
}) => Product(
  id: id,
  name: name,
  category: Category.classics,
  description: seasonal
      ? 'A classic mango cake available during mango season.'
      : 'Choose a one-pound or two-pound cake.',
  photo: photo,
  options: [ProductOption('1 lb', one), ProductOption('2 lb', two)],
  featured: featured,
  seasonal: seasonal,
);

const quotedDesignDescription =
    'Tell us about your occasion and the design you have in mind. '
    'The bakery will review your request and confirm the final price.';
const listedDesignDescription =
    'Order the listed cake design and add a note with your cake message or other requests.';
const listedCakePrices = {
  'birthday-cake': 2500,
  'anniversary-cake': 2800,
  'graduation-cake': 2700,
  'wedding-cake': 6500,
};

Product custom(String id, String name, {bool featured = false}) => Product(
  id: id,
  name: name,
  category: Category.custom,
  photo: '$id.jpg',
  description: listedDesignDescription,
  options: [ProductOption('Custom design', listedCakePrices[id]!)],
  featured: featured,
);

Product cookie(
  String id,
  String name,
  String description, {
  required int price,
  String photo = '',
  bool featured = false,
}) => Product(
  id: id,
  name: name,
  category: Category.cookies,
  description: description,
  photo: photo,
  options: [ProductOption('Single cookie', price)],
  featured: featured,
);

const menuRevision = 3;
const photoRevision = 3;
const refinedProductPhotos = {
  'nutty-choc-chip': (previous: '', current: 'nutty-chocolate-chip.jpg'),
  'chocolate-ganache': (
    previous: 'ganache-cake.jpg',
    current: 'ganache-cake-cutout.png',
  ),
  'pineapple-cake': (
    previous: 'pineapple-cake.jpg',
    current: 'pineapple-cake-cutout.png',
  ),
  'chocolate-cupcakes': (
    previous: 'chocolate-cupcakes.jpg',
    current: 'chocolate-cupcakes-cutout.png',
  ),
  'oreo-cake': (previous: '', current: 'oreo-cake-cutout.png'),
};
const suppliedProductPhotos = {
  'chocolate-malt': 'chocolate-malt.jpg',
  'red-velvet-cookie': 'red-velvet-cookie.jpg',
  'vanilla-sundae': 'vanilla-sundae.jpg',
  'chocolate-cupcakes': 'chocolate-cupcakes.jpg',
  'caramel-cupcakes': 'caramel-cupcakes.jpg',
  'cupcake-bouquet': 'cupcake-bouquet.jpg',
  'choco-heaven-tub': 'choco-heaven-tub.jpg',
  'dholki-cake': 'dholki-cake.jpg',
  'lily-cake': 'lily-cake.jpg',
  'nikkah-cake': 'nikkah-cake.jpg',
};
const reassignedMenuCategories = {
  'brownies': Category.brownies,
  'custom-cupcakes': Category.custom,
  'chocolate-cupcakes': Category.classics,
};
const addedBestSellers = {
  'pineapple-cake',
  'pistachio-cake',
  'classic-choc-chip',
};

const newMenuProducts = [
  Product(
    id: 'cupcake-bouquet',
    name: 'Cupcake Bouquet',
    category: Category.custom,
    description: 'Six cupcakes arranged as a bouquet. Add any colour preferences in the notes.',
    options: [ProductOption('6-cupcake bouquet', 1950)],
    featured: true,
  ),
  Product(
    id: 'choco-heaven-tub',
    name: 'Choco Heaven Tub',
    category: Category.specials,
    description: 'A chocolate dessert served in an individual tub.',
    options: [ProductOption('Single dessert tub', 650)],
  ),
  Product(
    id: 'bento-gift-box',
    name: 'Bento Gift Box',
    category: Category.gifts,
    description: 'A personalized bento cake gift box.',
    photo: 'bento-gift-box.jpg',
    options: [ProductOption('Gift box', 1800)],
  ),
  Product(
    id: 'banana-bread',
    name: 'Banana Bread',
    category: Category.monthly,
    description: 'This month’s banana bread with dark chocolate swirls, sold by the loaf.',
    photo: 'banana-bread.jpg',
    options: [ProductOption('Whole loaf', 1250)],
    featured: true,
  ),
  Product(
    id: 'dholki-cake',
    name: 'Dholki Cake',
    category: Category.custom,
    description: 'Order the listed dholki design and add your cake message in the notes.',
    options: [ProductOption('2 lb', 3800)],
  ),
  Product(
    id: 'lily-cake',
    name: 'Lily Cake',
    category: Category.custom,
    description: 'Order the listed lily-inspired design and add your cake message in the notes.',
    options: [ProductOption('2 lb', 4200)],
    featured: true,
  ),
  Product(
    id: 'nikkah-cake',
    name: 'Nikkah Cake',
    category: Category.custom,
    description: 'Order the listed nikkah design and add your cake message in the notes.',
    options: [ProductOption('2 lb', 4800)],
    featured: true,
  ),
  Product(
    id: 'oreo-cake',
    name: 'Oreo Cake',
    category: Category.classics,
    description: 'A chocolate cookie cake in one-pound and two-pound sizes.',
    options: [ProductOption('1 lb', 1500), ProductOption('2 lb', 3000)],
  ),
  Product(
    id: 'caramel-cupcakes',
    name: 'Caramel Cupcakes',
    category: Category.classics,
    description: 'Caramel cupcakes by the box.',
    options: [
      ProductOption('Pack of 4', 800),
      ProductOption('Pack of 6', 1200),
    ],
  ),
];

final starterCatalog =
    [
          classic('chocolate-malt', 'Chocolate Malt Cake', '', 1300, 2600),
          classic(
            'chocolate-ganache',
            'Chocolate Ganache Cake',
            'ganache-cake.jpg',
            1500,
            3000,
            featured: true,
          ),
          classic(
            'pineapple-cake',
            'Pineapple Cake',
            'pineapple-cake.jpg',
            1200,
            2400,
            featured: true,
          ),
          classic(
            'mango-cake',
            'Mango Cake',
            'mango-cake.jpg',
            1150,
            2300,
            seasonal: true,
          ),
          classic(
            'pistachio-cake',
            'Pistachio Cake',
            'pistachio-cake.jpg',
            1300,
            2600,
            featured: true,
          ),
          custom('birthday-cake', 'Birthday Cake', featured: true),
          custom('anniversary-cake', 'Anniversary Cake'),
          custom('graduation-cake', 'Graduation Cake'),
          custom('wedding-cake', 'Wedding Cake'),
          cookie(
            'classic-choc-chip',
            'Classic Chocolate Chip',
            'Our classic chocolate chip flavour.',
            price: 250,
            photo: 'chunky-cookies.jpg',
            featured: true,
          ),
          cookie(
            'nutty-choc-chip',
            'Nutty Chocolate Chip',
            'Chocolate chip cookies with nuts.',
            price: 300,
          ),
          cookie(
            'red-velvet-cookie',
            'Red Velvet Cream Cheese',
            'Red velvet cookies with a cream cheese filling.',
            price: 300,
          ),
          const Product(
            id: 'brownies',
            name: 'Fudge Brownies',
            category: Category.brownies,
            description:
                'Choose a box size and add fondant lettering if you like.',
            photo: 'classic-brownie.jpg',
            featured: true,
            fondant: true,
            options: [
              ProductOption('Pack of 3', 450),
              ProductOption('Pack of 9', 950),
            ],
          ),
          const Product(
            id: 'vanilla-sundae',
            name: 'Vanilla Sundae',
            category: Category.specials,
            description: 'Order at least two sundaes. You can mix flavours.',
            options: [ProductOption('Single sundae', 250)],
            sundae: true,
          ),
          const Product(
            id: 'chocolate-sundae',
            name: 'Chocolate Sundae',
            category: Category.specials,
            description: 'Order at least two sundaes. You can mix flavours.',
            photo: 'chocolate-sundae.jpg',
            sundae: true,
            options: [ProductOption('Single sundae', 300)],
          ),
          const Product(
            id: 'custom-cupcakes',
            name: 'Customized Cupcakes',
            category: Category.custom,
            description:
                'Pick a box size and tell us about your colours or theme.',
            photo: 'cupcakes-box.jpg',
            options: [
              ProductOption('Pack of 4', 650),
              ProductOption('Pack of 6', 950),
            ],
          ),
          const Product(
            id: 'chocolate-cupcakes',
            name: 'Classic Chocolate Cupcakes',
            category: Category.classics,
            description: 'Classic chocolate cupcakes by the box.',
            options: [
              ProductOption('Pack of 4', 750),
              ProductOption('Pack of 6', 1100),
            ],
          ),
          ...newMenuProducts,
        ]
        .map((product) {
          final photo =
              refinedProductPhotos[product.id]?.current ??
              suppliedProductPhotos[product.id];
          return photo == null
              ? product
              : Product.fromJson({...product.toJson(), 'photo': photo});
        })
        .toList(growable: false);
