'use strict';

const { randomUUID } = require('node:crypto');

const stages = ['placed', 'confirmed', 'preparing', 'delivery', 'delivered', 'cancelled'];
const stageNames = {
  placed: 'Placed', confirmed: 'Confirmed', preparing: 'Preparing',
  delivery: 'Out for delivery', delivered: 'Delivered', cancelled: 'Cancelled',
};
const deliveryPolicy = 'Cookies and Classic Cakes are delivered Monday through Thursday. Customized cakes are available throughout the week.';
const customPolicy = 'For a new design, use the custom cake form and share the occasion, date, size, flavour and design. The bakery will reply with a quote.';

function fail(status, message) {
  throw Object.assign(new Error(message), { status });
}

function text(value, label, max, required = true) {
  if (value == null && !required) return '';
  const clean = typeof value === 'string' ? value.trim() : '';
  if ((required && !clean) || clean.length > max) fail(400, `Enter a valid ${label}.`);
  return clean;
}

function number(value, label, min, max) {
  if (!Number.isSafeInteger(value) || value < min || value > max) {
    fail(400, `Enter a valid ${label}.`);
  }
  return value;
}

function choice(value, label, choices) {
  if (!choices.includes(value)) fail(400, `Choose a valid ${label}.`);
  return value;
}

function email(value) {
  const address = text(value, 'email address', 160).toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(address)) fail(400, 'Enter a valid email address.');
  return address;
}

function phone(value) {
  const result = text(value, 'phone number', 24);
  if (!/^\+?[0-9 ()-]+$/.test(result) || result.replace(/\D/g, '').length < 7) {
    fail(400, 'Enter a valid phone number.');
  }
  return result;
}

function calendarDay(value) {
  const result = text(value, 'date', 10);
  const day = new Date(`${result}T00:00:00.000Z`);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(result) || Number.isNaN(+day) ||
      day.toISOString().slice(0, 10) !== result) fail(400, 'Enter a valid date.');
  return day;
}

function pakistanDay(now = new Date()) {
  return new Date(now.getTime() + 5 * 3600000).toISOString().slice(0, 10);
}

function chooseOrder(state, id, user) {
  const order = state.orders.find(item => item.id === id);
  if (!order || (user.role !== 'owner' && order.customerId !== user.id)) {
    fail(404, 'That order was not found.');
  }
  return order;
}

function buildOrder(state, input, customer) {
  const deliveryType = choice(input.deliveryType, 'fulfilment method', ['delivery', 'pickup']);
  const paymentType = choice(input.paymentType, 'payment method', ['cash', 'bank']);
  const date = calendarDay(input.deliveryDate);
  if (input.deliveryDate < pakistanDay()) fail(400, 'Choose today or a future date.');
  const time = text(input.deliveryTime, 'time', 5);
  if (!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(time)) fail(400, 'Choose a valid time.');
  if (!Array.isArray(input.lines) || input.lines.length < 1 || input.lines.length > 30) {
    fail(400, 'Add between 1 and 30 bag items.');
  }
  const quantities = new Map();
  let subtotal = 0;
  let sundaes = 0;
  const lines = input.lines.map(request => {
    if (request == null || typeof request !== 'object') fail(400, 'Check your bag items.');
    const product = state.products.find(item => item.id === request.productId && item.active);
    if (!product) fail(409, 'An item in your bag is no longer available.');
    const option = product.options.find(item => item.label === request.option);
    if (!option || option.price == null || product.customQuote) {
      fail(409, `${product.name} needs a separate quote.`);
    }
    const quantity = number(request.count, 'quantity', 1, 99);
    const count = (quantities.get(product.id) ?? 0) + quantity;
    if (count > 99 || (product.stock != null && count > product.stock)) {
      fail(409, `There is insufficient stock for ${product.name}.`);
    }
    quantities.set(product.id, count);
    if (product.sundae) sundaes += quantity;
    if (deliveryType === 'delivery' && ['cookies', 'classics'].includes(product.category) &&
        [0, 5, 6].includes(date.getUTCDay())) {
      fail(400, 'Choose Monday through Thursday for cookie and classic cake deliveries.');
    }
    const fondant = product.fondant === true && request.fondant === true;
    const notes = text(request.notes, 'cake notes', 250, false);
    const price = option.price + (fondant ? 150 : 0);
    subtotal += price * quantity;
    return {
      productId: product.id, name: product.name, option: option.label,
      quantity, fondant, notes, price,
    };
  });
  if (sundaes === 1) fail(400, 'Order at least two sundaes. You can mix flavours.');
  const name = text(input.name, 'name', 80);
  const address = deliveryType === 'delivery' ? text(input.address, 'delivery address', 250) : '';
  const customerPhone = phone(input.phone);
  for (const [id, quantity] of quantities) {
    const product = state.products.find(item => item.id === id);
    if (product.stock != null) product.stock -= quantity;
  }
  return {
    id: `WTTB-${randomUUID().replace(/-/g, '').slice(0, 16).toUpperCase()}`,
    customerId: customer.id, name, phone: customerPhone, address, lines,
    items: lines.map(item => `${item.quantity} × ${item.name} · ${item.option}` +
      (item.fondant ? ' · Fondant lettering' : '') + (item.notes ? ` · ${item.notes}` : '')),
    subtotal, deliveryFee: 0, total: subtotal, paymentType, paymentStatus: 'unpaid',
    deliveryType, deliveryDate: input.deliveryDate, deliveryTime: time,
    createdAt: new Date().toISOString(), stage: 'placed', needsQuote: false,
  };
}

function releaseStock(state, order) {
  for (const line of order.lines) {
    const product = state.products.find(item => item.id === line.productId);
    if (product && product.stock != null) product.stock += line.quantity;
  }
}

function notify(state, recipient, title, message, { reminderKey = null, event = null } = {}) {
  state.notifications.unshift({
    id: randomUUID(), recipient, title, message, reminderKey, event, seen: false, createdAt: new Date().toISOString(),
  });
}

function classifyComplaint(message) {
  const lower = message.toLowerCase();
  const category = /lat[eht]|delay|didn.?t arrive|der se/.test(lower) ? 'Late delivery'
    : /wrong|galat|missing|different/.test(lower) ? 'Wrong or missing order'
    : /payment|refund|transfer|paisa|charged/.test(lower) ? 'Payment issue'
    : /damage|broken|crush|ruin|quality|stale|toot|kharab|allerg/.test(lower) ? 'Quality issue'
    : 'General support';
  const priority = /allerg|hospital|unsafe|sick|urgent|emergency|today|damag|crush/.test(lower) ? 'High' : 'Normal';
  const sentiment = /upset|angry|unhappy|disappoint|terrible|awful|naraz|worst/.test(lower)
    ? 'Frustrated' : 'Neutral';
  const damaged = /damage|broken|crush|smashed|toot/.test(lower);
  const reply = damaged
    ? 'Did the cake arrive damaged, or was it damaged after you received it? Would you like the bakery to fix it? The owner will review your answers.'
    : 'Thank you for telling us. The bakery owner will review your request and reply in the support ticket.';
  return { category, priority, sentiment, reply };
}

module.exports = {
  email, phone, text, number, choice, fail, calendarDay, pakistanDay, stages,
  stageNames, deliveryPolicy, customPolicy, chooseOrder, buildOrder,
  releaseStock, notify, classifyComplaint,
};
