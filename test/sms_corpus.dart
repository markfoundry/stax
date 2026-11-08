// Synthetic bank alerts for the SMS parser. Every name, account digit and
// reference number is made up.
import 'package:stax/data/local/enums.dart';

typedef Expect = ({
  int paise,
  TransactionType type,
  String? merchant,
  String? last4,
  bool transfer,
});

const _e = TransactionType.expense;
const _i = TransactionType.income;

Expect debit(int paise, String? merchant, String? last4) =>
    (paise: paise, type: _e, merchant: merchant, last4: last4, transfer: false);
Expect credit(int paise, String? merchant, String? last4) =>
    (paise: paise, type: _i, merchant: merchant, last4: last4, transfer: false);
Expect transfer(int paise, TransactionType type, String? last4) =>
    (paise: paise, type: type, merchant: null, last4: last4, transfer: true);

/// (sender, body, expected or null when the message must be skipped).
/// For transfers only amount, type, last4 and the flag are checked.
final List<(String, String, Expect?)> smsCorpus = [
  // HDFC
  (
    'AX-HDFCBK',
    'Rs.250.00 debited from A/c **1234 on 08-11-26 to VPA swiggy.store@axisbank (UPI Ref No 600011112222). Not you? Call the bank.',
    debit(25000, 'swiggy.store@axisbank', '1234'),
  ),
  (
    'VM-HDFCBK',
    'Spent Rs.1,234.56 on HDFC Bank Card x4321 at AMAZON PAY on 2026-11-08:10:15:20. Avl Lmt: Rs.50,000.00',
    debit(123456, 'amazon pay', '4321'),
  ),
  (
    'JD-HDFCBK',
    'Money Received - INR 5,000.00 in your A/c XX1234 on 08-11-26 from ACME TRADERS. Avl bal: INR 25,000.00',
    credit(500000, 'acme traders', '1234'),
  ),
  (
    'AX-HDFCBK',
    'Update! INR 499.00 debited from A/c XX1234 on 07-11-26. Info: UPI-600022223333-NETFLIX. Avl bal: INR 9,501.00',
    debit(49900, 'netflix', '1234'),
  ),
  (
    'VK-HDFCBK',
    'Rs 15,000.00 debited from A/c XX1234 towards your credit card XX9876 on 08-11-26.',
    transfer(1500000, _e, '1234'),
  ),
  // ICICI
  (
    'VM-ICICIB',
    'ICICI Bank Acct XX123 debited for Rs 1,250.00 on 08-Nov-26; ZOMATO LTD credited. UPI:600033334444. Call the bank for dispute.',
    debit(125000, 'zomato', '123'),
  ),
  (
    'AD-ICICIB',
    'Dear Customer, Acct XX123 is credited with Rs 2,000.00 on 08-Nov-26 from RAVI KUMAR. UPI:600044445555-ICICI Bank.',
    credit(200000, 'ravi kumar', '123'),
  ),
  (
    'VM-ICICIT',
    'INR 899.00 spent using ICICI Bank Card XX5566 on 08-Nov-26 on MYNTRA. Avl Limit: INR 40,000.00.',
    debit(89900, 'myntra', '5566'),
  ),
  (
    'AX-ICICIB',
    'Payment of INR 12,000.00 received towards your ICICI Bank Credit Card XX5566. Thank you.',
    transfer(1200000, _i, '5566'),
  ),
  // SBI
  (
    'VM-SBIUPI',
    'Dear UPI user A/C X4567 debited by 150.0 on date 08Nov26 trf to CHAI POINT Refno 600055556666. If not u? call the bank. -SBI',
    debit(15000, 'chai point', '4567'),
  ),
  (
    'BZ-SBIUPI',
    'Dear SBI UPI User, ur A/cX4567 credited by Rs500 on 08Nov26 by (Ref no 600066667777)',
    credit(50000, null, '4567'),
  ),
  (
    'AD-SBIINB',
    'Rs.2000 withdrawn at SBI ATM S1AB0001 from A/c XX4567 on 08-11-26. Avl Bal Rs.8000',
    debit(200000, 'sbi atm s1ab0001', '4567'),
  ),
  (
    'VM-SBIINB',
    'Your A/c XX4567 credited INR 45,000.00 on 01-11-26 by NEFT from GLOBEX PAYROLL. Avl Bal INR 60,000.00',
    credit(4500000, 'globex payroll', '4567'),
  ),
  (
    'VK-SBICRD',
    'Rs.3,450.00 spent on your SBI Credit Card ending 7788 at DMART on 08/11/26.',
    debit(345000, 'dmart', '7788'),
  ),
  // Axis
  (
    'AX-AXISBK',
    'INR 1,200.00 debited from A/c no. XX5678 on 08-11-2026 at BIGBASKET. Avl Bal INR 5,000.00',
    debit(120000, 'bigbasket', '5678'),
  ),
  (
    'VM-AXISBK',
    'Spent INR 640 on Axis Bank Card no. XX8899 at UBER INDIA on 08-11-26. Avl Limit INR 20,000',
    debit(64000, 'uber', '8899'),
  ),
  (
    'JM-AXISBK',
    'INR 750.00 credited to A/c no. XX5678 on 08-11-26 by UPI from priya.s@okaxis. Avl Bal INR 5,750.00',
    credit(75000, 'priya.s@okaxis', '5678'),
  ),
  (
    'AX-AXISBK',
    'Rs 10,000 transferred to own account XX9900 from A/c XX5678 on 08-11-26.',
    transfer(1000000, _e, '9900'),
  ),
  // Kotak
  (
    'AD-KOTAKB',
    'Sent Rs.500.00 from Kotak Bank AC X3344 to fresh.mart@ybl on 08-11-26.UPI Ref 600077778888. Not you, report at the bank site',
    debit(50000, 'fresh.mart@ybl', '3344'),
  ),
  (
    'VM-KOTAKB',
    'Received Rs.1,000.00 in your Kotak Bank AC X3344 from amit.v@oksbi on 08-11-26.UPI Ref:600088889999.',
    credit(100000, 'amit.v@oksbi', '3344'),
  ),
  (
    'AX-KOTAKB',
    'Self transfer of Rs.2,500.00 from Kotak Bank AC X3344 to AC X1122 on 08-11-26.',
    transfer(250000, _e, '3344'),
  ),
  // Federal
  (
    'VM-FEDBNK',
    'Rs 300.00 debited from your A/c XX4455 to VPA ABC.Store@OKICICI on 08-11-2026. Federal Bank',
    debit(30000, 'abc.store@okicici', '4455'),
  ),
  (
    'AD-FEDBNK',
    'Rs 1,800.00 credited to your A/c XX4455 by IMPS from SUNIL TRADING on 08-11-2026.',
    credit(180000, 'sunil trading', '4455'),
  ),
  // IDFC
  (
    'VM-IDFCFB',
    'Your A/C XXXXXXX7788 has been debited with INR 999.00 on 08/11/2026 towards SPOTIFY. New Bal: INR 10,000.00',
    debit(99900, 'spotify', '7788'),
  ),
  (
    'AX-IDFCFB',
    'Your A/C XXXXXXX7788 has been credited with INR 300.00 on 08/11/2026 as refund from FLIPKART.',
    credit(30000, 'flipkart', '7788'),
  ),
  // UPI apps and wallets
  (
    'VM-PHONPE',
    'Paid Rs.180 to merchant.cafe@ybl from A/c XX2233 on 08-11-26.',
    debit(18000, 'merchant.cafe@ybl', '2233'),
  ),
  (
    'AD-GPAYIN',
    'You paid \u20b9 220.00 to Rapido Bike via UPI from account ending 6677.',
    debit(22000, 'rapido bike', '6677'),
  ),
  (
    'VK-PAYTMB',
    'Paid Rs.120 to Chai Corner from Paytm Balance. Updated Balance: Rs.880. Txn ID: 600099990000',
    debit(12000, 'chai corner', null),
  ),
  (
    'AX-PAYTMB',
    'Rs.400 received from neha.r@paytm in your Paytm Payments Bank a/c XX5511.',
    credit(40000, 'neha.r@paytm', '5511'),
  ),
  (
    'VM-PAYTMB',
    'Rs 2,999 paid to CRED for credit card bill payment from a/c XX5511.',
    transfer(299900, _e, '5511'),
  ),
  // Cards
  (
    'VM-HSBCIN',
    'INR 2,345.00 spent on credit card ending 1029 at RELIANCE FRESH on 08-11-26.',
    debit(234500, 'reliance fresh', '1029'),
  ),
  (
    'AD-SCBANK',
    'Purchase of INR 560.00 at APOLLO PHARMACY on card ending 3141 on 08-11-26 was successful.',
    debit(56000, 'apollo pharmacy', '3141'),
  ),
  (
    'VM-YESBNK',
    'INR 75.00 spent on Yes Bank Card XX2718 at METRO RAIL on 08-11-26.',
    debit(7500, 'metro rail', '2718'),
  ),
  (
    'AX-INDUSB',
    'Rs.1,499.00 spent at BOOKMYSHOW using IndusInd Card XX1618 on 08-11-26.',
    debit(149900, 'bookmyshow', '1618'),
  ),
  // NEFT / IMPS / RTGS
  (
    'VM-PNBSMS',
    'Rs. 25,000.00 transferred to ROHAN MEHTA via IMPS from A/c XX1414 on 08-11-26. Ref 600010102020',
    debit(2500000, 'rohan mehta', '1414'),
  ),
  (
    'AD-BOBTXN',
    'Rs.8,000 credited to A/c XX2121 on 08-11-26 by NEFT from INITECH SERVICES. Bal Rs.18,000',
    credit(800000, 'initech services', '2121'),
  ),
  (
    'VM-CANBNK',
    'An amount of INR 3,000.00 has been DEBITED to your account XX3131 on 08-11-2026 towards RENT HOUSE OWNER. Total Avail.bal INR 12,000.00',
    debit(300000, 'rent house owner', '3131'),
  ),
  (
    'AX-UNIONB',
    'A/c *4141 Dr for Rs.650.00 on 08-11-26 by UPI to grocer.hub@ibl. Avl Bal Rs.3,350.00',
    debit(65000, 'grocer.hub@ibl', '4141'),
  ),
  (
    'VM-UNIONB',
    'A/c *4141 Cr for Rs.1,100.00 on 08-11-26 by UPI from kiran.p@okhdfcbank. Avl Bal Rs.4,450.00',
    credit(110000, 'kiran.p@okhdfcbank', '4141'),
  ),
  // Refunds and reversals
  (
    'AD-HDFCBK',
    'Refund of Rs 499.00 from MYNTRA has been credited to your HDFC Bank Card XX4321 on 08-11-26.',
    credit(49900, 'myntra', '4321'),
  ),
  (
    'VM-ICICIB',
    'Rs 250.00 reversed to your Acct XX123 for txn at FOODMART on 05-11-26.',
    credit(25000, 'foodmart', '123'),
  ),
  (
    'AX-SBIINB',
    'Reversal of INR 1,000.00 credited to your A/c XX4567 for failed ATM withdrawal on 07-11-26.',
    null, // mentions "failed": skipped on purpose, never guessed
  ),
  // Extra amount formats
  (
    'VM-HDFCBK',
    'Rs 500/- debited from A/c XX1234 at CITY PETROL PUMP on 08-11-26.',
    debit(50000, 'city petrol pump', '1234'),
  ),
  (
    'AD-KOTAKB',
    'INR500 spent on Kotak Card XX3344 at PIZZA PALACE on 08-11-26.',
    debit(50000, 'pizza palace', '3344'),
  ),
  (
    'VK-AXISBK',
    '\u20b91,050.50 debited from A/c XX5678 at ZEPTO on 08-11-26.',
    debit(105050, 'zepto', '5678'),
  ),
  (
    'AX-ICICIB',
    'Rs.60.00 debited from Acct XX123 at PARKING ZONE B on 08-Nov-26.',
    debit(6000, 'parking zone b', '123'),
  ),

  // --- Must be skipped ---
  (
    'AX-HDFCBK',
    '482913 is your OTP for a transaction of Rs 1,500.00 at AMAZON on HDFC Bank Card XX4321. Do not share.',
    null,
  ),
  (
    'VM-ICICIB',
    'Use one-time password 553311 to complete payment of INR 999 at FLIPKART.',
    null,
  ),
  (
    'VM-SBIUPI',
    'Your verification code is 7712. Rs 1 will be debited for verification.',
    null,
  ),
  (
    'AD-HDFCBK',
    'Congratulations! You are pre-approved for a Personal Loan of up to Rs 5,00,000. Apply now.',
    null,
  ),
  (
    'VM-AXISBK',
    'Special offer: get 10% cashback up to Rs 500 on your next purchase with Axis Card.',
    null,
  ),
  (
    'AX-KOTAKB',
    'Instant loan of Rs 2,00,000 credited in minutes. You are eligible, click to know more.',
    null,
  ),
  (
    'VM-HDFCBK',
    'Txn of Rs 2,000.00 at RELIANCE DIGITAL on HDFC Bank Card XX4321 failed due to insufficient balance.',
    null,
  ),
  (
    'AD-ICICIB',
    'Your transaction of INR 650.00 at SWIGGY was declined. Card XX5566.',
    null,
  ),
  (
    'VM-SBIUPI',
    'UPI txn of Rs 300 to merchant@ybl is unsuccessful. Amount if debited will be refunded.',
    null,
  ),
  (
    'AX-HDFCBK',
    'Rs 649.00 will be debited from A/c XX1234 on 10-11-26 for NETFLIX autopay.',
    null,
  ),
  (
    'VM-AXISBK',
    'E-mandate registered: Rs 199.00 to be debited monthly from A/c XX5678 for SPOTIFY.',
    null,
  ),
  (
    'AD-ICICIT',
    'Your ICICI Bank Credit Card XX5566 bill of Rs 12,000.00 is due on 15-11-26. Minimum amount due Rs 600.00.',
    null,
  ),
  (
    'VM-SBICRD',
    'Reminder: Total due Rs 8,450 and minimum due Rs 423 on SBI Card ending 7788. Due date 18-11-26.',
    null,
  ),
  ('AX-HDFCBK', 'Avl bal in A/c XX1234 is Rs 10,000.00 as on 08-11-26.', null),
  (
    'VM-KOTAKB',
    'Your available balance in AC X3344 is INR 4,210.55 as of 08-11-26.',
    null,
  ),
  (
    'VK-PAYTMB',
    'neha.r@paytm has requested Rs 300.00 from you. Pay now on the app.',
    null,
  ),
  (
    'AD-GPAYIN',
    'Collect request of Rs 1,200 from unknown.user@okaxis. Approve only if you know the sender.',
    null,
  ),
  (
    '+919800000001',
    'Rs.250.00 debited from A/c XX1234 to VPA swiggy.store@axisbank. Call me back.',
    null,
  ),
  (
    '9800000002',
    'You received Rs 5,000.00 in A/c XX1234 from ACME. Share OTP to claim bonus.',
    null,
  ),
  ('08800000003', 'Spent Rs 900 at AMAZON on card XX4321.', null),
  (
    'VM-HDFCBK',
    'Thank you for banking with us. Visit the nearest branch for KYC update.',
    null,
  ),
];
