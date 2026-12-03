// Second synthetic SMS set: awkward formats the first corpus does not cover
// (balance before the amount, multi-line bodies, "transferred to your a/c",
// card-payment receipts, autopay executions, security footers). Every name,
// account digit and reference number is made up.
import 'package:stax/data/local/enums.dart';

import 'sms_corpus.dart';

/// Merchant is not asserted (the text has no reliable counterparty).
const anyMerchant = '\u0000any';

const _e = TransactionType.expense;
const _i = TransactionType.income;

final List<(String, String, Expect?)> smsCorpusExtra = [
  (
    'AX-HDFCBK',
    'Rs.1,23,456.78 debited from A/c **1234 on 08-11-26 to VPA builder.pay@okicici (UPI Ref No 600012340001).',
    debit(12345678, 'builder.pay@okicici', '1234'),
  ),
  (
    'JD-HDFCBK',
    'Update! INR 85,000.00 credited to your A/c XX1234 on 01-11-26\nInfo: NEFT-ACME CORP-SALARY NOV\nAvl bal: INR 1,05,000.00',
    credit(8500000, 'salary nov', '1234'),
  ),
  (
    'AX-HDFCBK',
    'Rs.10,000.00 withdrawn from ATM using HDFC Bank Card x4321 on 08-11-26 at ATM HDFC BLR 002. Avl Bal Rs.45,000.00',
    debit(1000000, 'atm hdfc blr 002', '4321'),
  ),
  (
    'VM-HDFCBK',
    'Available balance in A/c XX1234 is Rs 10,000.00. Rs 500.00 debited from A/c XX1234 at CITY CAFE on 08-11-26.',
    debit(50000, 'city cafe', '1234'),
  ),
  (
    'AX-HDFCBK',
    'Rs.649.00 debited from a/c **1234 on 08-11-26 towards NETFLIX via UPI Mandate (UMN: nf1234567@hdfcbank).',
    debit(64900, 'netflix', '1234'),
  ),
  (
    'VM-HDFCBK',
    'Payment Alert: We have received payment of Rs. 15,000.00 on your HDFC Bank Credit Card ending 4321 on 08-NOV-2026. Thank you.',
    transfer(1500000, _i, '4321'),
  ),
  (
    'VM-HDFCBK',
    'Statement for your HDFC Bank Credit Card ending 4321 is generated. Total Amount Due Rs.12,345.00, Minimum Amount Due Rs.617.00. Pay by 28-11-26.',
    null,
  ),
  (
    'AX-HDFCBK',
    'Rs.250.00 debited from A/c XX1234 on 08-11-26 to VPA shop@ybl. Rs.5.00 convenience fee also applied. Avl Bal Rs.9,000.00',
    debit(25000, 'shop@ybl', '1234'),
  ),
  (
    'VM-HDFCBK',
    'Rs 320.00 spent on HDFC Bank Card x4321 at DOMINOS on 08-11-26. Do not share OTP/CVV with anyone.',
    debit(32000, 'dominos', '4321'),
  ),
  (
    'AD-HDFCBK',
    'Rs 250.00 debited from A/c XX1234 at SWIGGY on 08-11-26. For help email care@hdfcbank.com or call the bank.',
    debit(25000, 'swiggy', '1234'),
  ),
  (
    'VM-SBIINB',
    'Dear Customer, A/c X4567 is debited by Rs.12,500.00 on 05Nov26 for EMI of Loan A/c 5566. Bal Rs.30,000',
    debit(1250000, null, '4567'),
  ),
  (
    'AD-SBIINB',
    'Rs.5,000.00 has been transferred to your A/c XX4567 by RAVI KUMAR via IMPS on 08-11-26.',
    credit(500000, 'ravi kumar', '4567'),
  ),
  (
    'VM-SBIINB',
    'Rs.1,000.00 transferred from A/c XX4567 to ROHAN MEHTA on 08-11-26 via IMPS. Ref 600012340002',
    debit(100000, 'rohan mehta', '4567'),
  ),
  (
    'VK-SBICRD',
    'We have received payment of Rs 5,000.00 on your SBI Card ending 7788 on 08/11/26. Thank you for your payment.',
    transfer(500000, _i, '7788'),
  ),
  (
    'VK-SBICRD',
    'Your SBI Card ending 7788 statement is generated. Total amount due Rs 8,450.00. Pay by 18/11/26.',
    null,
  ),
  (
    'AX-SBIINB',
    'Your NACH debit of Rs 5,000 for loan EMI returned unpaid due to insufficient funds.',
    null,
  ),
  (
    'AX-ICICIB',
    'Dear Customer, your ICICI Bank Account XX123 has been credited with INR 1,00,000.00 on 01-Nov-26. Info: NEFT-ACME CORP-SALARY. The Available Balance is INR 1,20,000.00.',
    credit(10000000, 'salary', '123'),
  ),
  (
    'VM-ICICIT',
    'USD 12.00 spent using ICICI Bank Card XX5566 on 08-Nov-26 on NETFLIX (INR 1,000.00). Avl Limit: INR 40,000.00.',
    debit(100000, 'netflix', '5566'),
  ),
  (
    'AD-ICICIB',
    'Dear Customer, Acct XX123 is credited with Rs 2,50,000.00 on 08-Nov-26 by RTGS from GLOBEX LOGISTICS. Avl Bal Rs 3,00,000.00',
    credit(25000000, 'globex logistics', '123'),
  ),
  (
    'AX-AXISBK',
    'INR 500.00 debited from A/c no. XX5678 on 08-11-26 11:15:30. Info- UPI/P2M/600012340003/CAFE COFFEE DAY. Not you? SMS BLOCK UPI to 18001035577',
    debit(50000, 'cafe coffee day', '5678'),
  ),
  (
    'VM-AXISBK',
    'Spent Card no. XX8899 INR 2,450.00 08-11-26 11:15:30 SWIGGY INSTAMART Avl Lmt INR 1,00,000.00. SMS BLOCK 8899 to 5676766 if not you',
    debit(245000, null, '8899'),
  ),
  (
    'AX-AXISBK',
    'INR 62,500.00 credited to A/c no. XX5678 on 01-11-26 by NEFT-GLOBEX PAYROLL. Avl Bal INR 70,000.00',
    credit(6250000, anyMerchant, '5678'),
  ),
  (
    'AD-KOTAKB',
    'Dear Customer, Rs 2,000.00 credited to A/c XX3344 on 08-11-26 UPI Ref 600012340004. -Kotak',
    credit(200000, null, '3344'),
  ),
  (
    'VM-KOTAKB',
    'Rs.7,500.00 paid via IMPS from Kotak Bank AC X3344 to LANDLORD S SHARMA on 08-11-26. Ref 600012340005',
    debit(750000, 'landlord s sharma', '3344'),
  ),
  (
    'AD-KOTAKB',
    'Rs 499.00 will be debited from your Kotak A/c XX3344 on 10-11-26 towards HOTSTAR via UPI AutoPay.',
    null,
  ),
  (
    'VM-PNBSMS',
    'A/c XX1414 debited INR 3,250.00 on 08-11-26 TRF TO BIGBAZAAR. Avl Bal INR 14,750.00 CR',
    debit(325000, 'bigbazaar', '1414'),
  ),
  (
    'AD-PNBSMS',
    'Dear Customer, A/c XX1414 credited by Rs.4,000.00 on 08-11-26 by UPI from sneha.g@okaxis. Avl Bal Rs.9,000.00',
    credit(400000, 'sneha.g@okaxis', '1414'),
  ),
  (
    'VM-CANBNK',
    'Your A/c XX3131 is credited with Rs.15,000.00 on 08-11-2026 by NEFT-ACME LTD. Available balance Rs.27,000.00 -Canara Bank',
    credit(1500000, anyMerchant, '3131'),
  ),
  (
    'AD-BOBTXN',
    'Rs.1,200.00 Dr. from A/C XXXXXX2121 and Cr. to VPA dairy.shop@ybl (UPI Ref 600012340006) on 08-11-26-BOB',
    debit(120000, 'dairy.shop@ybl', '2121'),
  ),
  (
    'VM-BOBTXN',
    'Rs.800.00 Cr. to A/C XXXXXX2121 on 08-11-26 from VPA anil.k@okhdfc (UPI Ref 600012340007)',
    credit(80000, 'anil.k@okhdfc', '2121'),
  ),
  (
    'VM-IDFCFB',
    'Your A/C XXXXXXX7788 has been debited with INR 15,000.00 on 08/11/2026 towards CRED CLUB. UPI Ref 600012340008',
    transfer(1500000, _e, '7788'),
  ),
  (
    'AX-IDFCFB',
    'INR 25,000.00 credited to your A/C XXXXXXX7788 on 08/11/2026 via IMPS from ROHAN MEHTA. New Bal: INR 35,000.00',
    credit(2500000, 'rohan mehta', '7788'),
  ),
  (
    'VM-YESBNK',
    'Rs.1,000.00 debited from A/c XX2718 on 08-11-26 for ATM WDL at YES BANK ATM MG ROAD. Avl Bal Rs.4,000.00',
    debit(100000, 'yes bank atm mg road', '2718'),
  ),
  (
    'VM-FEDBNK',
    'Rs 4,999 debited from A/c XX4455 on 08-11-26 at AMAZON PAY INDIA. Bal Rs 12,001 -Federal Bank',
    debit(499900, 'amazon pay', '4455'),
  ),
  (
    'VK-PAYTMB',
    'Rs 1,500 sent from your Paytm Payments Bank a/c XX5511 to ramesh@paytm on 08-11-26. Bal: Rs 8,500',
    debit(150000, 'ramesh@paytm', '5511'),
  ),
  (
    'AX-PAYTMB',
    'Rs 2,000 added to your Paytm Wallet. Updated balance Rs 2,880.',
    null,
  ),
  (
    'AD-GPAYIN',
    'Rs 150.50 received from PRIYA SHAH on Google Pay. UPI Ref 600012340009',
    credit(15050, 'priya shah', null),
  ),
  (
    'VM-KOTAKB',
    'Rs 500.00 credited to your VPA me.k@okhdfc from VPA friend.p@ybl on 08-11-26 (UPI Ref 600012340010)',
    credit(50000, 'friend.p@ybl', null),
  ),
  (
    'VM-HDFCBK',
    'Rs.12,500.00 debited from A/c XX1234 on 05-11-26 towards your PERSONAL LOAN A/c 5566 EMI. Avl Bal Rs.30,000.00',
    debit(1250000, anyMerchant, '1234'),
  ),
  (
    'VK-SBICRD',
    'Rs.5,000.00 spent on your SBI Card ending 7788 at AMAZON on 08/11/26. You are eligible to convert this to EMI. Check offers on the app.',
    debit(500000, 'amazon', '7788'),
  ),
  (
    'AD-KOTAKB',
    'Your Kotak Credit Card XX3344 was used for Rs 500 at XYZ STORE on 08-11-26.',
    debit(50000, 'xyz store', '3344'),
  ),
  (
    'AX-SBIINB',
    'Cash deposit of Rs 5,000.00 in A/c XX4567 at CDM on 08-11-26.',
    credit(500000, 'cdm', '4567'),
  ),
  (
    'AX-SBIINB',
    'Cash withdrawal of Rs 5,000.00 from A/c XX4567 at SBI ATM MG ROAD on 08-11-26.',
    debit(500000, 'sbi atm mg road', '4567'),
  ),
  (
    'VM-PNBSMS',
    'A/c XX1414 debited 250.00 INR on 08-11-26 at CITY CAFE',
    debit(25000, 'city cafe', '1414'),
  ),
  (
    'VM-HDFCBK',
    'INR 4,500.00 spent on HDFC Bank Card x4321 @ AMAZON on 2026-11-08:10:15:20',
    debit(450000, 'amazon', '4321'),
  ),
  (
    'AD-HDFCBK',
    'Rs 1,550.00 deducted from your A/c XX1234 on 08-11-26 towards LIC PREMIUM.',
    debit(155000, 'lic premium', '1234'),
  ),
  (
    'VM-AXISBK',
    'Rs 499.00 charged to your Axis Bank Card XX8899 at NETFLIX on 08-11-26.',
    debit(49900, 'netflix', '8899'),
  ),
  (
    'VM-AXISBK',
    'Flat Rs 500 off on your first order with Swiggy. Use code SAVE500. T&C apply.',
    null,
  ),
  (
    'AX-PAYTMB',
    'Pay Rs 200 at partner stores and get Rs 50 cashback credited in 48 hours. Offer valid till 30 Nov',
    null,
  ),
  (
    'AD-HDFCBK',
    'Your EMI of Rs 12,500 is due on 05-12-26. Please maintain sufficient balance in A/c XX1234.',
    null,
  ),
  (
    'AX-HDFCBK',
    'A/c XX1234 mini statement: 05-11 Dr 250.00 06-11 Cr 1000.00 Bal 9,750.00',
    null,
  ),
];
