'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { createApp } = require('./index');
const { buildReply } = require('./assistant');
const { pakistanDay } = require('./rules');

test('remembered customer sessions refresh and revoke independently', async t => {
  const { app, db } = await createApp({
    JWT_SECRET: 'local-test-secret-keep-production-keys-private',
    OWNER_EMAIL: 'owner@example.test', OWNER_PASSWORD: 'TestOwner907',
  }, { file: ':memory:' });
  const server = await new Promise(resolve => {
    const running = app.listen(0, '127.0.0.1', () => resolve(running));
  });
  t.after(async () => {
    await new Promise(resolve => server.close(resolve));
    await db.close();
  });
  const base = `http://127.0.0.1:${server.address().port}/api/`;
  const request = (path, body, token) => fetch(base + path, {
    method: body ? 'POST' : 'GET', headers: {
      'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}),
    }, body: body && JSON.stringify(body),
  });
  const credentials = { email: 'mobile@example.test', password: 'MobilePassword1', rememberSession: true };
  const signup = await request('auth/signup', { ...credentials, name: 'Mobile Customer', phone: '03000000000' });
  assert.equal(signup.status, 201);
  const first = await signup.json();
  const second = await (await request('auth/login', credentials)).json();
  assert.equal(first.refreshToken.length, 43);
  assert.notEqual(first.refreshToken, second.refreshToken);
  const refresh = await request('auth/refresh', { refreshToken: first.refreshToken });
  assert.equal(refresh.headers.get('cache-control'), 'no-store');
  const resumed = await refresh.json();
  assert.equal(resumed.user.id, first.user.id);
  assert.equal((await request('session', null, resumed.token)).status, 200);
  assert.equal((await request('auth/logout', { refreshToken: first.refreshToken })).status, 204);
  assert.equal((await request('auth/refresh', { refreshToken: first.refreshToken })).status, 401);
  assert.equal((await request('session', null, resumed.token)).status, 401);
  assert.equal((await request('auth/refresh', { refreshToken: second.refreshToken })).status, 200);
  const owner = await (await request('auth/login', {
    email: 'owner@example.test', password: 'TestOwner907', rememberSession: true,
  })).json();
  assert.equal(owner.refreshToken, undefined);
});

test('the bakery assistant turns a model refusal into a contact option', async () => {
  const state = { products: [], policies: {}, orders: [] };
  const result = await buildReply(state, 'What days do you deliver?', null,
    async () => "I'm sorry, but I can't assist with that.");
  assert.equal(result.needsHelp, true);
  assert.match(result.text, /Contact bakery/);
  assert.doesNotMatch(result.text, /sorry|Monday through Thursday/i);
  assert.deepEqual(result.sources, []);
  const plain = await buildReply(state, 'What days do you deliver?', null, null);
  assert.match(plain.text, /Monday through Thursday/);
  assert.equal(plain.needsHelp, undefined);
  const missingTime = await buildReply({ ...state, orders: [{
    id: 'WTTB-TEST123', customerId: 'customer', deliveryType: 'delivery',
    deliveryDate: '2026-12-17', stage: 'confirmed',
  }] }, 'When will I receive my order?', { id: 'customer', role: 'customer' }, null);
  assert.equal(missingTime.needsHelp, true);
  assert.match(missingTime.text, /Contact bakery to confirm the timing/);
});

test('Google sign-in links customer accounts and verifies account deletion', async t => {
  const identities = {
    returning: { uid: 'google-returning', email: 'returning@example.test' },
    newcomer: { uid: 'google-new', email: 'new@example.test', name: 'New Customer' },
    owner: { uid: 'google-owner', email: 'owner@example.test' },
    unverified: { uid: 'google-unverified', email: 'other@example.test', email_verified: false },
  };
  const { app, db } = await createApp({
    JWT_SECRET: 'local-test-secret-keep-production-keys-private',
    OWNER_EMAIL: 'owner@example.test',
    OWNER_PASSWORD: 'TestOwner907',
  }, {
    file: ':memory:',
    verifyFirebaseToken: async token => {
      if (!identities[token]) throw Error('Invalid token');
      return { firebase: { sign_in_provider: 'google.com' }, email_verified: true,
        auth_time: Math.floor(Date.now() / 1000), ...identities[token] };
    },
  });
  const server = await new Promise(resolve => {
    const running = app.listen(0, '127.0.0.1', () => resolve(running));
  });
  t.after(async () => {
    await new Promise(resolve => server.close(resolve));
    await db.close();
  });
  async function send(route, body, { method = 'POST', token } = {}) {
    return fetch(`http://127.0.0.1:${server.address().port}/api/${route}`, {
      method, headers: { 'Content-Type': 'application/json',
        ...(token ? { Authorization: `Bearer ${token}` } : {}) },
      body: JSON.stringify(body),
    });
  }
  const password = 'TestUser907';
  const signup = await send('auth/signup', {
    name: 'Returning Customer', email: 'returning@example.test', phone: '03000000000', password,
  });
  assert.equal(signup.status, 201);
  const original = (await signup.json()).user;
  assert.equal((await send('auth/google', { idToken: 'invalid' })).status, 401);
  assert.equal((await send('auth/google', { idToken: 'unverified' })).status, 401);
  assert.equal((await send('auth/google', { idToken: 'owner' })).status, 403);
  assert.equal((await send('auth/google', { idToken: 'returning' })).status, 409);
  assert.equal((await send('auth/google', { idToken: 'returning', password: 'WrongPassword' })).status, 401);
  const linked = await send('auth/google', { idToken: 'returning', password });
  assert.equal(linked.status, 200);
  assert.equal((await linked.json()).user.id, original.id);
  const repeat = await send('auth/google', { idToken: 'returning' });
  assert.equal((await repeat.json()).user.id, original.id);

  const signupWithGoogle = await send('auth/google', { idToken: 'newcomer' });
  assert.equal(signupWithGoogle.status, 200);
  const googleOnly = await signupWithGoogle.json();
  assert.equal(googleOnly.user.hasPassword, false);
  assert.equal((await send('auth/login', { email: 'new@example.test', password: 'TestOwner907' })).status, 401);
  const session = { method: 'DELETE', token: googleOnly.token };
  assert.equal((await send('profile', { idToken: 'returning' }, session)).status, 403);
  assert.equal((await send('profile', { idToken: 'newcomer' }, session)).status, 204);
});

test('customer order, owner updates, scoped tickets, reviews and reporting', async t => {
  const { app, db } = await createApp({
    JWT_SECRET: 'local-test-secret-keep-production-keys-private',
    OWNER_EMAIL: 'owner@example.test',
    OWNER_PASSWORD: 'TestOwner907',
  }, { file: ':memory:' });
  const server = await new Promise(resolve => {
    const running = app.listen(0, '127.0.0.1', () => resolve(running));
  });
  t.after(async () => {
    await new Promise(resolve => server.close(resolve));
    await db.close();
  });
  const base = `http://127.0.0.1:${server.address().port}/api/`;
  async function send(method, route, body, token, extra = {}) {
    const response = await fetch(base + route, {
      method, headers: {
        'Content-Type': 'application/json', ...extra,
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      },
      ...(body == null ? {} : { body: JSON.stringify(body) }),
    });
    return { status: response.status, value: response.status === 204 ? null : await response.json() };
  }
  const anon = await send('GET', 'shop');
  assert.equal(anon.status, 200);
  assert.ok(anon.value.products.some(item => item.id === 'chocolate-ganache'));
  assert.equal(anon.value.products.some(item => item.category === 'monthly'), false);
  const oldCatalog = await send('GET', 'shop', null, null, { 'X-WTTB-Catalog-Version': '2' });
  assert.equal(oldCatalog.value.products.some(item => item.category === 'gifts'), false);
  const latestCatalog = await send('GET', 'shop', null, null, { 'X-WTTB-Catalog-Version': '3' });
  const photoCatalog = await send('GET', 'shop', null, null, { 'X-WTTB-Catalog-Version': '4' });
  assert.equal(latestCatalog.value.products.find(item => item.id === 'chocolate-ganache').photo, 'ganache-cake.jpg');
  assert.equal(photoCatalog.value.products.find(item => item.id === 'chocolate-ganache').photo, 'ganache-cake-cutout.png');
  assert.equal(photoCatalog.value.products.find(item => item.id === 'oreo-cake').photo, 'oreo-cake-cutout.png');
  assert.equal(photoCatalog.value.products.find(item => item.id === 'nutty-choc-chip').photo, 'nutty-chocolate-chip.jpg');
  const gift = latestCatalog.value.products.find(item => item.category === 'gifts');
  assert.equal(gift.name, 'Bento Gift Box');
  assert.equal(gift.options[0].price, 1800);
  const monthlyDrop = latestCatalog.value.products.find(item => item.category === 'monthly');
  assert.equal(monthlyDrop.name, 'Banana Bread');
  assert.equal(monthlyDrop.featured, true);
  assert.equal(monthlyDrop.options[0].price, 1250);
  for (const [id, featured] of [['dholki-cake', false], ['lily-cake', true], ['nikkah-cake', true]]) {
    const cake = latestCatalog.value.products.find(item => item.id === id);
    assert.equal(cake.category, 'custom');
    assert.equal(cake.featured, featured);
  }
  assert.equal(latestCatalog.value.products.find(item => item.id === 'oreo-cake').category, 'classics');
  const caramel = latestCatalog.value.products.find(item => item.id === 'caramel-cupcakes');
  assert.equal(caramel.category, 'classics');
  assert.equal(caramel.customQuote, false);
  assert.equal(caramel.options[0].price, 800);
  assert.ok(photoCatalog.value.products.every(item => !item.customQuote &&
    item.options.every(option => option.price > 0)));
  assert.deepEqual(latestCatalog.value.products.filter(item => item.category === 'specials')
    .map(item => item.id).sort(), ['choco-heaven-tub', 'chocolate-sundae', 'vanilla-sundae']);
  const bouquet = latestCatalog.value.products.find(item => item.id === 'cupcake-bouquet');
  assert.equal(bouquet.category, 'custom');
  assert.equal(bouquet.featured, true);
  assert.equal(latestCatalog.value.products.find(item => item.id === 'custom-cupcakes').category, 'custom');
  assert.equal(latestCatalog.value.products.find(item => item.id === 'chocolate-cupcakes').category, 'classics');
  const credentials = { name: 'First Customer', phone: '03000000000', password: 'TestUser907' };
  const first = await send('POST', 'auth/signup', { ...credentials, email: 'first@example.test' });
  const second = await send('POST', 'auth/signup', { ...credentials, email: 'second@example.test' });
  const owner = await send('POST', 'auth/login', { email: 'owner@example.test', password: 'TestOwner907' });
  assert.equal(first.status, 201);
  assert.equal(second.status, 201);
  assert.equal(owner.status, 200);
  assert.equal(owner.value.user.role, 'owner');
  const customerToken = first.value.token;
  const ownerToken = owner.value.token;
  const instagram = (await send('POST', 'ai/chat', { question: 'How do I contact the owner?' })).value;
  assert.match(instagram.text, /@wardatriestobake/);
  assert.match((await send('POST', 'ai/chat', { question: 'Can I speak to a human?' })).value.text, /@wardatriestobake/);
  assert.match((await send('POST', 'ai/chat', { question: 'What payment methods can I use?' })).value.text, /cash or bank transfer/);
  const namedCake = (await send('POST', 'ai/chat', { question: 'What is the price of Chocolate Ganache Cake?' })).value;
  assert.ok(namedCake.recommendations.length > 0);
  assert.ok(namedCake.recommendations.every(item => item.productId === 'chocolate-ganache'));
  const deliveryArea = (await send('POST', 'ai/chat', { question: 'Do you deliver to DHA?' })).value;
  assert.match(deliveryArea.text, /human support/i);
  assert.deepEqual(deliveryArea.recommendations, []);
  assert.equal((await send('POST', 'expenses', {}, customerToken)).status, 403);
  const orderInput = {
    lines: [{ productId: 'chocolate-ganache', option: '1 lb', count: 1 }],
    deliveryType: 'pickup', deliveryDate: pakistanDay(), deliveryTime: '15:00',
    paymentType: 'cash', name: 'Demo order', phone: '03000000000',
  };
  const order = await send('POST', 'orders', orderInput, customerToken, { 'Idempotency-Key': 'test-order' });
  assert.equal(order.status, 201);
  assert.equal(order.value.total, 1500);
  const repeated = await send('POST', 'orders', orderInput, customerToken, { 'Idempotency-Key': 'test-order' });
  assert.equal(repeated.value.id, order.value.id);
  const id = order.value.id;
  const firstSession = (await send('GET', 'session', null, customerToken)).value;
  assert.equal(firstSession.notifications.filter(item => item.event === 'orderPlaced').length, 1);
  const otherSession = (await send('GET', 'session', null, second.value.token)).value;
  assert.equal(otherSession.orders.length, 0);
  assert.equal(otherSession.notifications.some(item => item.event === 'orderPlaced'), false);
  assert.equal((await send('PUT', `orders/${id}`, { stage: 'cancelled' }, second.value.token)).status, 404);
  assert.equal((await send('PUT', `orders/${id}`, { stage: 'preparing', paymentStatus: 'paid' }, ownerToken)).status, 200);
  assert.match((await send('POST', 'ai/chat', { question: 'Where is my order?' }, customerToken)).value.text, /Preparing/);
  const arrival = (await send('POST', 'ai/chat', { question: 'when will i recieve my order' }, customerToken)).value;
  assert.match(arrival.text, /Requested pickup: .*3:00 PM/);
  assert.equal(arrival.orderReference, id);
  assert.deepEqual(arrival.recommendations, []);
  const followUp = (await send('POST', 'ai/chat', { question: 'When will it be ready?', orderReference: id }, customerToken)).value;
  assert.equal(followUp.orderReference, id);
  const change = (await send('POST', 'ai/chat', { question: 'can i change the pickup to delivery', orderReference: id }, customerToken)).value;
  assert.equal(change.needsHelp, true);
  assert.equal(change.orderReference, id);
  assert.match(change.text, /Contact bakery.*pickup and delivery/);
  assert.doesNotMatch(change.text, /Monday through Thursday/);
  const human = (await send('POST', 'ai/chat', { question: 'can you connect me with someone else?' }, customerToken)).value;
  assert.equal(human.needsHelp, true);
  assert.match(human.text, /Contact bakery/);
  assert.match(followUp.text, /Preparing/);
  assert.equal((await send('POST', 'ai/chat', { question: 'When?', orderReference: id }, customerToken)).value.orderReference, id);
  const privateOrder = (await send('POST', 'ai/chat', { question: 'When will it arrive?', orderReference: id }, second.value.token)).value;
  assert.doesNotMatch(privateOrder.text, new RegExp(id));
  assert.equal(privateOrder.orderReference, undefined);
  assert.deepEqual(privateOrder.recommendations, []);
  const schedule = (await send('POST', 'ai/chat', { question: 'When do you deliver orders?' }, customerToken)).value;
  assert.match(schedule.text, /Monday through Thursday/);
  assert.equal(schedule.orderReference, undefined);
  const roman = (await send('POST', 'ai/chat', { question: 'mera order kab milega' }, customerToken)).value;
  assert.equal(roman.orderReference, id);
  assert.match((await send('POST', 'ai/chat', { question: 'How do I order a customized cake?' })).value.text, /reply with a quote/);
  const suggestion = await send('POST', 'ai/chat', { question: 'Chocolate Ganache Cake under Rs 2000' });
  assert.ok(suggestion.value.recommendations.some(item => item.option === '1 lb'));
  assert.ok(suggestion.value.recommendations.every(item => item.price <= 2000));

  const ticket = await send('POST', 'complaints', {
    orderId: id, kind: 'complaint', message: 'The cake arrived damaged. Please fix it.',
  }, customerToken);
  assert.equal(ticket.status, 201);
  assert.equal(ticket.value.priority, 'High');
  assert.equal((await send('GET', 'session', null, second.value.token)).value.complaints.length, 0);
  assert.equal((await send('PUT', `complaints/${ticket.value.id}`, {
    status: 'Resolved', ownerResponse: 'We can arrange a replacement.',
  }, ownerToken)).status, 200);
  assert.equal((await send('PUT', 'reviews/chocolate-ganache', { rating: 5 }, customerToken)).status, 403);
  assert.equal((await send('PUT', `orders/${id}`, { stage: 'delivered' }, ownerToken)).status, 200);
  assert.equal((await send('PUT', `orders/${id}`, { stage: 'delivered' }, ownerToken)).status, 200);
  const completed = (await send('GET', 'session', null, customerToken)).value;
  assert.equal(completed.notifications.filter(item => item.event === 'orderCompleted').length, 1);
  const orderHistory = completed.orders.find(item => item.id === id).stageTimes;
  assert.ok(Date.parse(orderHistory.preparing) <= Date.parse(orderHistory.delivered));
  assert.equal(orderHistory.confirmed, undefined);
  const sale = { key: 'weekend-sale', title: 'Cookie sale', message: 'Cookie boxes are on sale this weekend.' };
  assert.equal((await send('POST', 'notifications/announcements', sale, customerToken)).status, 403);
  for (let retry = 0; retry < 2; retry++) {
    assert.equal((await send('POST', 'notifications/announcements', sale, ownerToken)).value.recipients, 2);
  }
  for (const token of [customerToken, second.value.token]) {
    const session = (await send('GET', 'session', null, token)).value;
    const updates = session.notifications.filter(item => item.event === 'announcement');
    assert.equal(updates.length, 1);
    assert.equal(updates[0].message, sale.message);
  }
  assert.equal((await send('PUT', 'reviews/chocolate-ganache', { rating: 5, comment: 'Lovely cake' }, customerToken)).status, 200);
  assert.equal((await send('POST', 'expenses', { date: pakistanDay(), category: 'Ingredients',
    description: 'Chocolate', amount: 500 }, ownerToken)).status, 201);
  const ownerSession = await send('GET', 'session', null, ownerToken);
  assert.equal(ownerSession.value.report.profit, 1000);
  assert.ok(ownerSession.value.notifications.some(item => item.title === 'New bakery order'));
  const cakeNotes = 'Write Happy Birthday. Please confirm the nut allergy note.';
  const listedCake = await send('POST', 'orders', {
    ...orderInput, lines: [{ productId: 'birthday-cake', option: 'Custom design', count: 1, notes: cakeNotes }],
  }, customerToken, { 'Idempotency-Key': 'listed-cake-order' });
  assert.equal(listedCake.status, 201);
  assert.equal(listedCake.value.total, 2500);
  assert.equal(listedCake.value.lines[0].notes, cakeNotes);
  const dholki = await send('POST', 'orders', {
    ...orderInput, lines: [{ productId: 'dholki-cake', option: '2 lb', count: 1 }],
  }, customerToken, { 'Idempotency-Key': 'priced-dholki-cake' });
  assert.equal(dholki.status, 201);
  assert.equal(dholki.value.total, 3800);
  const unpriced = await send('POST', 'products', {
    name: 'Unpriced cake', category: 'custom',
    customQuote: true, options: [{ label: 'Standard', price: null }],
  }, ownerToken);
  assert.equal(unpriced.status, 400);
});
