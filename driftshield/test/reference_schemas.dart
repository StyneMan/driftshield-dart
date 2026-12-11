import 'package:driftshield/driftshield.dart';

/// The reference schemas from conformance/reference-schemas.md.
final DgObject<Map<String, Object?>> user = Dg.object('User', {
  'id': Dg.integer(),
  'emailAddress': Dg.string(aliases: ['mail']),
  'displayName': Dg.string(optional: true),
  'age': Dg.integer(optional: true, nullable: true),
  'role': Dg.enumOf(
    ['admin', 'editor', 'viewer'],
    optional: true,
    defaultValue: 'viewer',
    fallback: 'viewer',
  ),
  'active': Dg.boolean(optional: true, defaultValue: true),
  'tags': Dg.list(Dg.string(), optional: true),
  'createdAt': Dg.date(optional: true),
  'address': Dg.object(
    'Address',
    {
      'city': Dg.string(),
      'zip': Dg.string(),
      'country': Dg.string(defaultValue: 'US'),
    },
    optional: true,
  ),
});

final DgObject<Map<String, Object?>> orderItem = Dg.object('OrderItem', {
  'sku': Dg.string(),
  'qty': Dg.integer(defaultValue: 1),
  'price': Dg.number(),
});

final DgObject<Map<String, Object?>> order = Dg.object('Order', {
  'id': Dg.string(),
  'userId': Dg.integer(),
  'status': Dg.enumOf(['pending', 'paid', 'shipped', 'cancelled']),
  'total': Dg.number(),
  'items': Dg.list(orderItem),
  'placedAt': Dg.date(),
  'note': Dg.string(optional: true, nullable: true),
});

final DgObject<Map<String, Object?>> settings = Dg.object('Settings', {
  'version': Dg.literal(2),
  'flags': Dg.map(Dg.boolean(), defaultValue: const {}),
  'threshold': Dg.union<Object>([Dg.number(), Dg.string()]),
  'matrix': Dg.list(Dg.list(Dg.integer()), optional: true),
  'meta': Dg.any(optional: true),
});

final referenceSchemas = <String, DgSchema<Map<String, Object?>>>{
  'User': user,
  'Order': order,
  'Settings': settings,
};
