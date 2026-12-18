'use strict';

require('dotenv').config({ quiet: true });
const express = require('express');
const cors = require('cors');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const path = require('node:path');
const { createHash, randomBytes, randomUUID } = require('node:crypto');
const { openDatabase } = require('./database');
const { buildReply, makeGenerator } = require('./assistant');
const {
  text, number, email, phone, choice, fail, calendarDay, pakistanDay, stages,
  stageNames, chooseOrder, buildOrder, releaseStock, notify, classifyComplaint,
} = require('./rules');
const catalog = require('./catalog.json');
const addedProductIds = new Set([
  'banana-bread', 'dholki-cake', 'lily-cake', 'nikkah-cake', 'oreo-cake', 'bento-gift-box',
  'caramel-cupcakes', 'choco-heaven-tub', 'cupcake-bouquet',
]);
const addedProducts = catalog.filter(item => addedProductIds.has(item.id));
const menuRevision = 3;
const photoRevision = 3;
const previousPhotos = new Map([
  ['nutty-choc-chip', ''], ['chocolate-ganache', 'ganache-cake.jpg'],
  ['pineapple-cake', 'pineapple-cake.jpg'], ['chocolate-cupcakes', 'chocolate-cupcakes.jpg'],
  ['oreo-cake', ''],
]);
const refinedPhotos = new Map(catalog.filter(item => previousPhotos.has(item.id))
  .map(item => [item.id, item.photo]));
const suppliedPhotoIds = new Set([
  'chocolate-malt', 'red-velvet-cookie', 'vanilla-sundae',
  'chocolate-cupcakes', 'caramel-cupcakes', 'cupcake-bouquet', 'choco-heaven-tub',
  'dholki-cake', 'lily-cake', 'nikkah-cake',
]);
const suppliedPhotos = new Map(catalog.filter(item => suppliedPhotoIds.has(item.id))
  .map(item => [item.id, item.photo]));
const reassignedCategories = new Map([
  ['brownies', 'brownies'], ['custom-cupcakes', 'custom'], ['chocolate-cupcakes', 'classics'],
]);
const addedBestSellers = new Set(['pineapple-cake', 'pistachio-cake', 'classic-choc-chip']);
const listedDesigns = new Map(catalog.filter(item => item.category === 'custom' &&
  item.options.length === 1 && item.options[0].label === 'Custom design' && !item.customQuote)
  .map(item => [item.id, item]));
const catalogDefaults = new Map(catalog.map(item => [item.id, item]));
const quotedDesignDescription = 'Tell us about your occasion and the design you have in mind. ' +
  'The bakery will review your request and confirm the final price.';

function cleanUser(user) {
  const { id, name, email: address, phone: contact, role, addresses } = user;
  return { id, name, email: address, phone: contact, role, addresses,
    hasPassword: typeof user.passwordHash === 'string' };
}

function validatePassword(value) {
  const password = text(value, 'password', 64);
  if (password.length < 8 || !/[a-z]/i.test(password) || !/\d/.test(password) ||
      Buffer.byteLength(password) > 72) {
    fail(400, 'Use at least 8 characters, including a letter and a number.');
  }
  return password;
}

function rateLimit(limit, duration) {
  const attempts = new Map();
  return (req, res, next) => {
    const now = Date.now();
    if (attempts.size > 700) {
      for (const [key, value] of attempts) if (value.until <= now) attempts.delete(key);
      if (attempts.size > 700 && !attempts.has(req.ip)) return next(Object.assign(
        Error('Please try again shortly.'), { status: 429 },
      ));
    }
    let record = attempts.get(req.user?.id ?? req.ip);
    if (!record || record.until <= now) record = { count: 0, until: now + duration };
    attempts.set(req.user?.id ?? req.ip, record);
    record.count++;
    if (record.count > limit) return next(Object.assign(
      Error('Too many requests. Please wait before trying again.'), { status: 429 },
    ));
    next();
  };
}

function summary(state) {
  const today = pakistanDay();
  const month = today.slice(0, 7);
  const orders = state.orders.filter(item => item.stage !== 'cancelled');
  const paid = orders.filter(item => item.paymentStatus === 'paid' && item.paidDate?.startsWith(month));
  const expenses = state.expenses.filter(item => item.date.startsWith(month));
  const sales = paid.reduce((sum, order) => sum + order.total, 0);
  const cost = expenses.reduce((sum, item) => sum + item.amount, 0);
  return {
    month, sales, expenses: cost, profit: sales - cost,
    today: orders.filter(item => item.createdAt.slice(0, 10) === today).length,
    pendingPayments: orders.filter(item => item.paymentStatus !== 'paid').length,
    upcoming: orders.filter(item => item.deliveryDate >= today && item.stage !== 'delivered').length,
  };
}

function productInput(input, existing) {
  if (!Array.isArray(input.options) || input.options.length < 1 || input.options.length > 12) {
    fail(400, 'Add between one and twelve product sizes or pack options.');
  }
  const options = input.options.map(row => ({
    label: text(row?.label, 'size or pack name', 60),
    price: number(row?.price, 'price', 1, 1000000),
  }));
  if (new Set(options.map(item => item.label.toLowerCase())).size !== options.length) fail(400, 'Use different names for each size.');
  const photo = text(input.photo, 'catalog image', 70, false);
  if (photo && !/^[\w-]+\.jpg$/.test(photo)) fail(400, 'Choose a catalog image.');
  const uploadedPhoto = text(input.uploadedPhoto, 'uploaded photo', 950000, false);
  if (uploadedPhoto && !/^[A-Za-z0-9+/]+={0,2}$/.test(uploadedPhoto)) fail(400, 'Choose a valid photo.');
  return {
    id: existing?.id ?? randomUUID(),
    name: text(input.name, 'product name', 100),
    category: choice(input.category, 'category', ['classics', 'custom', 'cookies', 'specials', 'monthly', 'brownies', 'gifts']),
    description: text(input.description, 'description', 600, false),
    stock: input.stock == null ? null : number(input.stock, 'stock quantity', 0, 100000),
    photo, uploadedPhoto: uploadedPhoto || null, options, customQuote: false,
    active: input.active !== false, featured: input.featured === true,
    seasonal: input.seasonal === true, sundae: input.sundae === true, fondant: input.fondant === true,
  };
}

async function createApp(environment = process.env, options = {}) {
  const secret = environment.JWT_SECRET;
  if (Buffer.byteLength(secret ?? '') < 32) throw Error('Set a JWT_SECRET of at least 32 bytes.');
  const ownerEmail = email(environment.OWNER_EMAIL);
  const ownerPassword = validatePassword(environment.OWNER_PASSWORD);
  const passwordHash = await bcrypt.hash(ownerPassword, 11);
  const db = await openDatabase({
    mongo: environment.MONGODB_URI,
    file: options.file ?? path.join(__dirname, 'data', 'wttb.sqlite'),
    initial: {
      users: [{ id: randomUUID(), name: 'WTTB Bakery', email: ownerEmail, phone: '',
        role: 'owner', passwordHash, revision: 0, addresses: [] }],
      menuRevision, photoRevision, products: catalog, orders: [], complaints: [], expenses: [], reviews: [],
      notifications: [], policies: {}, supportEmail: environment.SUPPORT_EMAIL || ownerEmail,
    },
  });
  const missingProducts = state => addedProducts.filter(item =>
    !state.products.some(existing => existing.id === item.id));
  const currentMenu = await db.read();
  if ((currentMenu.menuRevision ?? 0) < menuRevision ||
      (currentMenu.photoRevision ?? 0) < photoRevision || missingProducts(currentMenu).length) {
    await db.change(state => {
      state.products.push(...missingProducts(state));
      if ((state.menuRevision ?? 0) < menuRevision) {
        for (const item of state.products) {
          if ((state.menuRevision ?? 0) < 1) {
            item.category = reassignedCategories.get(item.id) ?? item.category;
            if (addedBestSellers.has(item.id)) item.featured = true;
          }
          const listed = listedDesigns.get(item.id);
          if (listed && item.customQuote && item.description === quotedDesignDescription &&
              item.options.length === 1 && item.options[0].label === listed.options[0].label &&
              item.options[0].price === listed.options[0].price) {
            item.customQuote = false;
            item.description = listed.description;
          }
          const pricedDefault = catalogDefaults.get(item.id);
          if ((state.menuRevision ?? 0) < 3 && item.customQuote &&
              item.options.every(option => option.price == null) && pricedDefault &&
              !pricedDefault.customQuote && pricedDefault.options.every(option => option.price != null)) {
            item.customQuote = false;
            item.options = pricedDefault.options;
            item.description = pricedDefault.description;
          }
        }
        state.menuRevision = menuRevision;
      }
      if ((state.photoRevision ?? 0) < photoRevision) {
        const previous = state.photoRevision ?? 0;
        for (const item of state.products) {
          if (previous < 1) item.photo = suppliedPhotos.get(item.id) ?? item.photo;
          if (previous < 2 && item.id === 'nutty-choc-chip' && item.photo === 'nutty-choc-chip.jpg') {
            item.photo = '';
          }
          if (previous < 3 && previousPhotos.has(item.id) && (item.photo ?? '') === previousPhotos.get(item.id)) {
            item.photo = refinedPhotos.get(item.id);
          }
        }
        state.photoRevision = photoRevision;
      }
    });
  }
  const generator = options.generator ?? makeGenerator(environment);
  let verifyFirebaseToken = options.verifyFirebaseToken;
  if (!verifyFirebaseToken && environment.FIREBASE_PROJECT_ID) {
    const { getApps, initializeApp } = require('firebase-admin/app');
    const { getAuth } = require('firebase-admin/auth');
    const projectId = environment.FIREBASE_PROJECT_ID;
    const name = `wttb-${projectId}`;
    const firebase = getApps().find(app => app.name === name) ?? initializeApp({ projectId }, name);
    verifyFirebaseToken = token => getAuth(firebase).verifyIdToken(token);
  }
  const googleIdentity = async token => {
    if (!verifyFirebaseToken) fail(503, 'Google sign-in has not been configured for WTTB.');
    const idToken = text(token, 'Google sign-in token', 12000);
    let claims;
    try {
      claims = await verifyFirebaseToken(idToken);
    } catch (error) {
      if (error.code === 'auth/internal-error' || error.code?.startsWith('app/')) {
        fail(503, 'Google sign-in is temporarily unavailable.');
      }
      fail(401, 'Google sign-in expired. Please try again.');
    }
    if (claims.firebase?.sign_in_provider !== 'google.com' || !claims.email_verified || !claims.email) {
      fail(401, 'Use a Google account with a verified email address.');
    }
    if (!Number.isFinite(claims.auth_time) || claims.auth_time < Date.now() / 1000 - 300) {
      fail(401, 'Google sign-in expired. Please try again.');
    }
    return { uid: claims.uid, email: email(claims.email),
      name: typeof claims.name === 'string' ? claims.name.trim().slice(0, 80) : '' };
  };
  const app = express();
  app.disable('x-powered-by');
  app.use(express.json({ limit: '1mb' }));
  if (environment.CORS_ORIGIN) app.use(cors({ origin: environment.CORS_ORIGIN }));
  const route = fn => (req, res, next) => Promise.resolve().then(() => fn(req, res)).catch(next);
  const authLimit = rateLimit(12, 60000);
  const aiLimit = rateLimit(20, 60000);
  const writeLimit = rateLimit(20, 60000);
  const tokenFor = (user, session) => jwt.sign({ revision: user.revision,
    ...(session ? { sid: session.id } : {}),
  }, secret, {
    algorithm: 'HS256', subject: user.id, issuer: 'wttb', audience: 'wttb-mobile', expiresIn: '12h',
  });

  const tokenHash = token => createHash('sha256').update(token).digest('hex');
  const refreshHash = input => {
    if (typeof input !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(input)) {
      fail(401, 'Your session expired. Sign in again.');
    }
    return tokenHash(input);
  };
  const liveSession = (session, user) => session.userId === user.id &&
    session.revision === user.revision && session.expiresAt > Date.now();

  async function signInResponse(user, rememberSession) {
    if (!rememberSession || user.role !== 'customer') {
      return { token: tokenFor(user), user: cleanUser(user) };
    }
    const refreshToken = randomBytes(32).toString('base64url');
    const session = {
      id: randomUUID(), userId: user.id, revision: user.revision,
      hash: tokenHash(refreshToken), expiresAt: Date.now() + 30 * 24 * 60 * 60 * 1000,
    };
    await db.change(state => {
      if (!state.users.some(current => current.id === user.id && current.revision === user.revision)) {
        fail(401, 'Your session expired. Sign in again.');
      }
      state.customerSessions = (state.customerSessions ?? []).filter(item => item.expiresAt > Date.now());
      state.customerSessions.push(session);
    });
    return { token: tokenFor(user, session), refreshToken, user: cleanUser(user) };
  }

  const authenticate = async (req, required) => {
    const header = req.get('authorization');
    if (!header && !required) return;
    if (!header?.startsWith('Bearer ')) fail(401, 'Please sign in.');
    let payload;
    try {
      payload = jwt.verify(header.slice(7), secret, {
        algorithms: ['HS256'], issuer: 'wttb', audience: 'wttb-mobile',
      });
    } catch (_) {
      fail(401, 'Your session expired. Sign in again.');
    }
    const state = await db.read();
    req.user = state.users.find(item => item.id === payload.sub && item.revision === payload.revision);
    if (!req.user || (payload.sid && !(state.customerSessions ?? []).some(session =>
      session.id === payload.sid && liveSession(session, req.user)))) {
      fail(401, 'Your session expired. Sign in again.');
    }
  };
  const signedIn = (req, res, next) => authenticate(req, true).then(() => next(), next);
  const optional = (req, res, next) => authenticate(req, false).then(() => next(), next);
  const owner = (req, res, next) => {
    if (req.user.role !== 'owner') return next(Object.assign(Error('Owner access required.'), { status: 403 }));
    next();
  };

  app.get('/health', route(async (_req, res) => res.json({
    ok: true, service: 'WTTB', modelConfigured: generator != null,
  })));
  app.use('/owner', express.static(path.join(__dirname, '..', 'build', 'owner-web'), {
    setHeaders(res) {
      res.set('Content-Security-Policy', "frame-ancestors 'none'");
      res.set('X-Content-Type-Options', 'nosniff');
      res.set('X-Robots-Tag', 'noindex');
    },
  }));
  app.use('/api/auth', (_req, res, next) => {
    res.set('Cache-Control', 'no-store');
    next();
  });
  app.post('/api/auth/signup', authLimit, route(async (req, res) => {
    const input = req.body ?? {};
    const user = {
      id: randomUUID(), name: text(input.name, 'name', 80), email: email(input.email),
      phone: phone(input.phone), role: 'customer', addresses: [], revision: 0,
      passwordHash: await bcrypt.hash(validatePassword(input.password), 11),
    };
    await db.change(state => {
      if (state.users.some(item => item.email === user.email)) fail(409, 'There is already an account for that email.');
      state.users.push(user);
    });
    res.status(201).json(await signInResponse(user, input.rememberSession === true));
  }));
  app.post('/api/auth/login', authLimit, route(async (req, res) => {
    const address = email(req.body?.email);
    const password = text(req.body?.password, 'password', 64);
    const state = await db.read();
    const user = state.users.find(item => item.email === address);
    const valid = await bcrypt.compare(password, user?.passwordHash ?? passwordHash);
    if (!user?.passwordHash || !valid) fail(401, 'The email or password did not match.');
    res.json(await signInResponse(user, req.body?.rememberSession === true));
  }));
  app.post('/api/auth/google', authLimit, route(async (req, res) => {
    const identity = await googleIdentity(req.body?.idToken);
    const state = await db.read();
    const existing = state.users.find(item => item.email === identity.email);
    const password = text(req.body?.password, 'password', 64, false);
    const confirmedHash = existing?.role === 'customer' && existing.passwordHash && password &&
      await bcrypt.compare(password, existing.passwordHash) ? existing.passwordHash : null;
    const user = await db.change(current => {
      const linked = current.users.find(item => item.firebaseUid === identity.uid);
      if (linked?.role === 'customer') return linked;
      const match = current.users.find(item => item.email === identity.email);
      if (linked || match?.role === 'owner' || match?.firebaseUid) {
        fail(403, 'Use the sign-in method already associated with this WTTB account.');
      }
      if (match) {
        if (!password) fail(409, 'Enter your WTTB password to link this Google account.');
        if (!confirmedHash || match.id !== existing?.id || match.passwordHash !== confirmedHash) {
          fail(401, 'Your WTTB password did not match.');
        }
        match.firebaseUid = identity.uid;
        return match;
      }
      const created = { id: randomUUID(), name: identity.name || 'WTTB customer',
        email: identity.email, phone: '', role: 'customer', addresses: [], revision: 0,
        firebaseUid: identity.uid };
      current.users.push(created);
      return created;
    });
    res.json(await signInResponse(user, req.body?.rememberSession === true));
  }));
  app.post('/api/auth/refresh', authLimit, route(async (req, res) => {
    const hash = refreshHash(req.body?.refreshToken);
    const state = await db.read();
    const session = (state.customerSessions ?? []).find(item => item.hash === hash);
    const user = session && state.users.find(item => item.id === session.userId && item.role === 'customer');
    if (!user || !liveSession(session, user)) fail(401, 'Your session expired. Sign in again.');
    res.json({ token: tokenFor(user, session), user: cleanUser(user) });
  }));
  app.post('/api/auth/logout', authLimit, route(async (req, res) => {
    const hash = refreshHash(req.body?.refreshToken);
    await db.change(state => {
      state.customerSessions = (state.customerSessions ?? []).filter(session => session.hash !== hash);
    });
    res.status(204).end();
  }));
  app.put('/api/profile', signedIn, route(async (req, res) => {
    const input = req.body ?? {};
    const user = await db.change(state => {
      const current = state.users.find(item => item.id === req.user.id);
      current.name = text(input.name, 'name', 80);
      current.phone = phone(input.phone);
      if (!Array.isArray(input.addresses) || input.addresses.length > 8) fail(400, 'Use up to 8 delivery addresses.');
      current.addresses = input.addresses.map(value => text(value, 'address', 240));
      return cleanUser(current);
    });
    res.json(user);
  }));
  app.delete('/api/profile', signedIn, writeLimit, route(async (req, res) => {
    if (req.user.role === 'owner') fail(403, 'The owner account cannot be deleted here.');
    if (req.user.passwordHash) {
      const password = text(req.body?.password, 'password', 64);
      if (!await bcrypt.compare(password, req.user.passwordHash)) fail(403, 'That password did not match.');
    } else {
      const identity = await googleIdentity(req.body?.idToken);
      if (identity.uid !== req.user.firebaseUid) fail(403, 'Confirm with the Google account you used to sign in.');
    }
    await db.change(state => {
      state.users = state.users.filter(item => item.id !== req.user.id);
      state.customerSessions = (state.customerSessions ?? []).filter(session => session.userId !== req.user.id);
    });
    res.status(204).end();
  }));
  app.get('/api/shop', optional, route(async (req, res) => {
    const state = await db.read();
    const user = req.user;
    const catalogVersion = Number(req.get('X-WTTB-Catalog-Version')) || 1;
    res.json({
      products: state.products.filter(item => (user?.role === 'owner' || item.active) &&
        (catalogVersion >= 2 || item.category !== 'monthly'))
        .map(item => catalogVersion < 3 && item.id === 'brownies' && item.category === 'brownies'
          ? { ...item, category: 'specials' } : item)
        .filter(item => catalogVersion >= 3 || !['brownies', 'gifts'].includes(item.category))
        .map(item => catalogVersion < 4 && refinedPhotos.has(item.id) && item.photo === refinedPhotos.get(item.id)
          ? { ...item, photo: previousPhotos.get(item.id) } : item),
      supportEmail: state.supportEmail,
      reviews: state.reviews.map(item => ({
        ...item, writable: item.customerId === user?.id,
        customerId: item.customerId === user?.id ? item.customerId : undefined,
      })),
    });
  }));
  app.get('/api/session', signedIn, route(async (req, res) => {
    const user = req.user;
    const isOwner = user.role === 'owner';
    let state = await db.read();
    if (isOwner) {
      const today = pakistanDay();
      const tomorrow = pakistanDay(new Date(Date.now() + 86400000));
      const due = snapshot => snapshot.orders.filter(order =>
        !['delivered', 'cancelled'].includes(order.stage) &&
        order.deliveryDate >= today && order.deliveryDate <= tomorrow &&
        !snapshot.notifications.some(item => item.reminderKey === `${order.id}:${order.deliveryDate}`));
      if (due(state).length) {
        await db.change(current => {
          for (const order of due(current)) {
            notify(current, 'owner', order.deliveryType === 'pickup' ? 'Upcoming pickup' : 'Upcoming delivery',
              `${order.id} · ${order.deliveryDate} at ${order.deliveryTime}`,
              { reminderKey: `${order.id}:${order.deliveryDate}` });
          }
        });
        state = await db.read();
      }
    }
    res.json({
      user: cleanUser(user),
      orders: state.orders.filter(item => isOwner || item.customerId === user.id),
      complaints: state.complaints.filter(item => isOwner || item.customerId === user.id),
      notifications: state.notifications.filter(item =>
        item.recipient === user.id || (isOwner && item.recipient === 'owner')).slice(0, 100),
      ...(isOwner ? { expenses: state.expenses, report: summary(state), policies: state.policies } : {}),
    });
  }));
  app.post('/api/products', signedIn, owner, route(async (req, res) => {
    const item = productInput(req.body ?? {});
    await db.change(state => state.products.push(item));
    res.status(201).json(item);
  }));
  app.put('/api/products/:id', signedIn, owner, route(async (req, res) => {
    const item = await db.change(state => {
      const index = state.products.findIndex(value => value.id === req.params.id);
      if (index < 0) fail(404, 'Product not found.');
      state.products[index] = productInput(req.body ?? {}, state.products[index]);
      return state.products[index];
    });
    res.json(item);
  }));
  app.delete('/api/products/:id', signedIn, owner, route(async (req, res) => {
    await db.change(state => {
      const item = state.products.find(value => value.id === req.params.id);
      if (!item) fail(404, 'Product not found.');
      // Hide the item while preserving references in older orders.
      item.active = false;
    });
    res.status(204).end();
  }));
  app.post('/api/orders', signedIn, writeLimit, route(async (req, res) => {
    if (req.user.role !== 'customer') fail(403, 'Place orders from a customer account.');
    const key = text(req.get('idempotency-key'), 'checkout reference', 100);
    const item = await db.change(state => {
      const previous = state.orders.find(order => order.customerId === req.user.id && order.checkoutKey === key);
      if (previous) return previous;
      const order = buildOrder(state, req.body ?? {}, req.user);
      order.checkoutKey = key;
      state.orders.unshift(order);
      notify(state, 'owner', 'New bakery order', `${order.id} · ${order.name}`);
      notify(state, order.customerId, 'Order placed', `We received order ${order.id}.`, { event: 'orderPlaced' });
      return order;
    });
    res.status(201).json(item);
  }));
  app.put('/api/orders/:id', signedIn, route(async (req, res) => {
    const input = req.body ?? {};
    const current = await db.change(state => {
      const order = chooseOrder(state, req.params.id, req.user);
      if (req.user.role === 'owner') {
        if (input.stage != null) {
          const next = choice(input.stage, 'order stage', stages);
          const terminal = ['delivered', 'cancelled'].includes(order.stage);
          if (terminal && next !== order.stage) fail(409, 'A completed or cancelled order cannot be reopened.');
          if (next !== order.stage) {
            if (next === 'cancelled') releaseStock(state, order);
            order.stage = next;
            (order.stageTimes ??= {})[next] = new Date().toISOString();
            if (next === 'delivered') {
              const outcome = order.deliveryType === 'pickup' ? 'picked up' : 'delivered';
              notify(state, order.customerId, 'Order completed', `Order ${order.id} was ${outcome}.`,
                { event: 'orderCompleted' });
            } else {
              notify(state, order.customerId, 'Order updated', `${order.id}: ${stageNames[next]}`);
            }
          }
        }
        if (input.paymentStatus != null) {
          order.paymentStatus = choice(input.paymentStatus, 'payment status', ['paid', 'unpaid']);
          order.paidDate = order.paymentStatus === 'paid' ? (order.paidDate ?? pakistanDay()) : null;
        }
      } else {
        if (order.stage !== 'placed') fail(409, 'Orders can only be changed before confirmation.');
        if (input.stage === 'cancelled') {
          releaseStock(state, order);
          order.stage = 'cancelled';
          (order.stageTimes ??= {}).cancelled = new Date().toISOString();
          notify(state, 'owner', 'Order cancelled', order.id);
        } else {
          if (order.deliveryType === 'delivery' && input.address != null) order.address = text(input.address, 'address', 250);
          if (input.phone != null) order.phone = phone(input.phone);
          if (input.notes != null) order.notes = text(input.notes, 'order notes', 300, false);
          notify(state, 'owner', 'Order details changed', order.id);
        }
      }
      return order;
    });
    res.json(current);
  }));
  app.post('/api/complaints', signedIn, writeLimit, route(async (req, res) => {
    const input = req.body ?? {};
    const message = text(input.message, 'support message', 1200);
    const orderId = text(input.orderId, 'order number', 50, false).toUpperCase();
    const kind = choice(input.kind ?? 'complaint', 'request type', ['complaint', 'custom', 'general']);
    const classification = kind === 'complaint' ? classifyComplaint(message)
      : { category: kind === 'custom' ? 'Custom cake' : 'General support', priority: 'Normal',
        sentiment: 'Neutral', reply: 'Your request is with the bakery owner.' };
    const ticket = {
      id: randomUUID(), customerId: req.user.id, customerName: req.user.name,
      orderId, kind, message, ...classification, status: 'Open', ownerResponse: '',
      createdAt: new Date().toISOString(),
    };
    await db.change(state => {
      if (orderId) chooseOrder(state, orderId, req.user);
      state.complaints.unshift(ticket);
      notify(state, 'owner', ticket.priority === 'High' ? 'Urgent support ticket' : 'New support request',
        `${ticket.category} · ${req.user.name}`);
    });
    res.status(201).json(ticket);
  }));
  app.put('/api/complaints/:id', signedIn, owner, route(async (req, res) => {
    const ticket = await db.change(state => {
      const item = state.complaints.find(value => value.id === req.params.id);
      if (!item) fail(404, 'Ticket not found.');
      item.status = choice(req.body?.status, 'ticket status', ['Open', 'In review', 'Resolved', 'Archived']);
      item.ownerResponse = text(req.body?.ownerResponse, 'owner response', 1200, false);
      notify(state, item.customerId, 'Support ticket updated', `${item.category}: ${item.status}`);
      return item;
    });
    res.json(ticket);
  }));
  function expense(input, id) {
    return {
      id, date: calendarDay(input.date).toISOString().slice(0, 10),
      category: choice(input.category, 'expense category', ['Ingredients', 'Packaging', 'Delivery', 'Utilities', 'Other']),
      description: text(input.description, 'description', 220),
      amount: number(input.amount, 'expense amount', 1, 10000000),
    };
  }
  app.post('/api/expenses', signedIn, owner, route(async (req, res) => {
    const item = expense(req.body ?? {}, randomUUID());
    await db.change(state => state.expenses.unshift(item));
    res.status(201).json(item);
  }));
  app.put('/api/expenses/:id', signedIn, owner, route(async (req, res) => {
    const item = expense(req.body ?? {}, req.params.id);
    await db.change(state => {
      const index = state.expenses.findIndex(value => value.id === item.id);
      if (index < 0) fail(404, 'Expense not found.');
      state.expenses[index] = item;
    });
    res.json(item);
  }));
  app.delete('/api/expenses/:id', signedIn, owner, route(async (req, res) => {
    await db.change(state => { state.expenses = state.expenses.filter(item => item.id !== req.params.id); });
    res.status(204).end();
  }));
  app.put('/api/reviews/:productId', signedIn, writeLimit, route(async (req, res) => {
    const item = await db.change(state => {
      const allowed = state.orders.some(order => order.customerId === req.user.id &&
        order.stage === 'delivered' && order.lines.some(line => line.productId === req.params.productId));
      if (!allowed) fail(403, 'Reviews are available after this product has been delivered.');
      const review = {
        id: randomUUID(), productId: req.params.productId, customerId: req.user.id,
        author: req.user.name.split(/\s+/)[0], rating: number(req.body?.rating, 'rating', 1, 5),
        comment: text(req.body?.comment, 'review', 360, false), createdAt: new Date().toISOString(),
      };
      state.reviews = state.reviews.filter(value => value.productId !== req.params.productId || value.customerId !== req.user.id);
      state.reviews.unshift(review);
      return review;
    });
    res.json(item);
  }));
  app.delete('/api/reviews/:productId', signedIn, route(async (req, res) => {
    await db.change(state => {
      state.reviews = state.reviews.filter(item => item.productId !== req.params.productId || item.customerId !== req.user.id);
    });
    res.status(204).end();
  }));
  app.put('/api/support', signedIn, owner, route(async (req, res) => {
    const supportEmail = email(req.body?.email);
    const entries = Object.entries(req.body?.policies ?? {});
    if (entries.length > 30) fail(400, 'Use up to 30 additional policies.');
    const policies = Object.fromEntries(entries.map(([key, value]) =>
      [text(key, 'policy title', 80), text(value, 'policy text', 1200)]));
    await db.change(state => { state.supportEmail = supportEmail; state.policies = policies; });
    res.json({ supportEmail, policies });
  }));
  app.post('/api/notifications/announcements', signedIn, owner, writeLimit, route(async (req, res) => {
    const key = text(req.body?.key, 'announcement reference', 100);
    const title = text(req.body?.title, 'title', 80);
    const message = text(req.body?.message, 'message', 300);
    const result = await db.change(state => {
      const sent = state.announcementBatches ??= [];
      const previous = sent.find(item => item.key === key);
      if (previous) {
        if (previous.title !== title || previous.message !== message) {
          fail(409, 'That announcement reference has already been used.');
        }
        return { recipients: previous.recipients };
      }
      const customers = state.users.filter(user => user.role === 'customer');
      for (const customer of customers) {
        notify(state, customer.id, title, message, { event: 'announcement' });
      }
      sent.push({ key, title, message, recipients: customers.length });
      return { recipients: customers.length };
    });
    res.status(201).json(result);
  }));
  app.put('/api/notifications/:id/read', signedIn, route(async (req, res) => {
    await db.change(state => {
      const notice = state.notifications.find(item => item.id === req.params.id &&
        (item.recipient === req.user.id || (req.user.role === 'owner' && item.recipient === 'owner')));
      if (!notice) fail(404, 'Notification not found.');
      notice.seen = true;
    });
    res.status(204).end();
  }));
  app.post('/api/ai/chat', optional, aiLimit, route(async (req, res) => {
    const question = text(req.body?.question, 'question', 500);
    res.json(await buildReply(await db.read(), question, req.user, generator, req.body?.orderReference));
  }));
  app.use((req, res) => res.status(404).json({ error: 'That page does not exist.' }));
  app.use((error, req, res, next) => { // Express requires all four parameters.
    const status = Number.isInteger(error.status) ? error.status : 500;
    if (status >= 500) console.error('WTTB request failed:', error.name);
    res.status(status).json({ error: status >= 500 ? 'The bakery server could not complete your request.' : error.message });
  });
  return { app, db };
}

if (require.main === module) {
  createApp().then(({ app }) => {
    const port = Number(process.env.PORT || process.env.WTTB_PORT || 8787);
    const host = process.env.WTTB_HOST || '127.0.0.1';
    app.listen(port, host, () => console.log(`WTTB server listening on ${host}:${port}`));
  }).catch(error => { console.error(error.message); process.exitCode = 1; });
}
module.exports = { createApp };
