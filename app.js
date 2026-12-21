// ── Hardcoded Supabase credentials ──────────────────────────────────────────
const SUPABASE_URL = 'https://ebaawpgxkaehnvicsxvd.supabase.co';
const SUPABASE_KEY = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImViYWF3cGd4a2FlaG52aWNzeHZkIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODI0NjI1NTYsImV4cCI6MjA5ODAzODU1Nn0.qsx3hCs7aKzbGSNsDjPibSyIbxAmecDk-2jMkWmed4o';

const state = {
  client: null,
  session: null,
  authMode: 'login',
  page: 'dashboard',
  business: null,
  role: null, // 'owner' | 'employee'
  settings: { low_stock_threshold: 10, default_gst: 12, default_unit: 'pcs' },
  products: [],
  variants: [],
  customers: [],
  invoices: [],
  invoiceItems: [],
  stockMovements: [],
  billLines: [],
};


const pages = {
  dashboard: ['Dashboard', 'Today at a glance'],
  products: ['Products', 'Manage inventory, pricing, GST and variants'],
  stock: ['Add Stock', 'Receive new stock and keep audit history'],
  billing: ['Billing', 'Prepare a Delivery Challan'],
  invoices: ['Challans', 'Browse saved transactions'],
  customers: ['Customers', 'Manage customer records'],
  reports: ['Reports', 'Sales summary for accounts'],
  settings: ['Business Setup', 'Profile and inventory defaults'],
};

const $ = (id) => document.getElementById(id);
const money = (n) => Number(n || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const today = () => new Date().toLocaleDateString('sv-SE', {timeZone:'Asia/Kolkata'});
const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (m) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));

function toast(message) {
  const el = document.createElement('div'); }