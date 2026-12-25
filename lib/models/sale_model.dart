import 'package:cloud_firestore/cloud_firestore.dart';

/// One balance payment collected against a sale after the goat was
/// delivered (Booking / Wait for Delivery final balance, or the unpaid
/// part of a Deliver Now sale).
///
/// Stored inside the sale document itself, in its `payments` list, so the
/// receipt gets the full payment history from the one document it already
/// loads, and a payment is recorded in the same transaction that checks
/// the balance. Collecting a balance never creates Finance revenue: the
/// revenue for the sale was already recorded in full at delivery.
class SalePayment {
  final double amount;
  final String method;
  final DateTime date;
  final String note;

  /// True once the payment was voided (entered by mistake). A voided
  /// payment stays in the list so the history and the numbering of the
  /// Finance entries (`sale_<id>_pay<N>`) never shift, but it no longer
  /// counts anywhere: see [Sale.billBalancePayments].
  final bool voided;
  final DateTime? voidedAt;
  final String voidReason;
  final String voidedByName;

  const SalePayment({
    required this.amount,
    required this.method,
    required this.date,
    this.note = '',
    this.voided = false,
    this.voidedAt,
    this.voidReason = '',
    this.voidedByName = '',
  });

  /// A payment taken through Customer Palai "Receive Payment" and applied
  /// to this sale. Its money also lives in the Palai payment, so it can
  /// only be corrected from there.
  bool get isPalaiSettlement =>
      note.trim().startsWith('Received with Customer Palai payment');

  /// Note prefix of a payment line that is really extra advance moved
  /// over from another booking of the same customer at delivery (see
  /// SalesService.completeWaitForDeliveryGroup).
  static const String bookingTransferPrefix = 'Adjusted from ';

  /// True for a line created by moving another booking's extra advance
  /// onto this sale. No new cash came in (the money was received as the
  /// other booking's advance), and the other booking was settled in the
  /// same transaction, so it can never be voided on its own.
  bool get isBookingTransfer => note.trim().startsWith(bookingTransferPrefix);

  factory SalePayment.fromMap(Map<String, dynamic> data) {
    final rawAmount = data['amount'];
    final rawDate = data['date'];
    final rawVoidedAt = data['voidedAt'];

    return SalePayment(
      amount: rawAmount is num
          ? rawAmount.toDouble()
          : double.tryParse(rawAmount?.toString() ?? '') ?? 0.0,
      method: (data['method'] ?? '').toString(),
      date: rawDate is Timestamp
          ? rawDate.toDate()
          : rawDate is DateTime
          ? rawDate
          : DateTime.fromMillisecondsSinceEpoch(0),
      note: (data['note'] ?? '').toString(),
      voided: data['voided'] == true,
      voidedAt: rawVoidedAt is Timestamp ? rawVoidedAt.toDate() : null,
      voidReason: (data['voidReason'] ?? '').toString(),
      voidedByName: (data['voidedByName'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'amount': amount,
      'method': method,
      'date': Timestamp.fromDate(date),
      if (note.trim().isNotEmpty) 'note': note.trim(),
      if (voided) 'voided': true,
      if (voided && voidedAt != null) 'voidedAt': Timestamp.fromDate(voidedAt!),
      if (voided && voidReason.trim().isNotEmpty)
        'voidReason': voidReason.trim(),
      if (voided && voidedByName.trim().isNotEmpty)
        'voidedByName': voidedByName.trim(),
    };
  }
}

/// A single Sale transaction, covering one or more goats.
///
/// Stored at:
/// farms/{farmId}/sales/{saleId}
///
/// Steps 1-4 (Section 2 of the Phase 4 plan) populate the shared fields.
/// Step 5 (Section 3) picks exactly one [deliveryType] and fills in that
/// branch's fields only — the other three branches' fields stay null.
/// This mirrors the plan's instruction to build each branch as its own
/// sub-task rather than one mega-form.
class Sale {
  final String id;

  // ---------------------------------------------------------------------
  // GOATS (Task 2.1)
  // ---------------------------------------------------------------------

  final List<String> goatIds;

  // ---------------------------------------------------------------------
  // LOT SALE
  // ---------------------------------------------------------------------
  //
  // A sale made straight from a Purchase Lot has NO goat ids: the goats are
  // anonymous inside the lot, so the sale carries a quantity instead.

  /// Firestore doc id of the lot sold from (PUR-0007). Empty for a sale of
  /// individual goats.
  final String lotDocId;

  /// Goats sold from the lot. 0 for a sale of individual goats.
  final int lotQuantity;

  /// Where the sold goats were: [sourceSupplier] or [sourceFarm]. Empty for
  /// a sale of individual goats.
  final String sourceLocation;

  /// For a supplier-sourced lot sale: how many of [lotQuantity] goats were
  /// already received at the farm when the delivery was completed, so they
  /// were handed over from the farm rather than the supplier. 0 otherwise.
  /// Needed to reverse a delivered sale correctly.
  final int farmHandoverQty;

  /// The lot's cost per goat at the moment of sale. Profit is worked out
  /// from this snapshot (x [lotQuantity]) so a later receiving or cost edit
  /// can never change the profit already recognised. Null for a sale of
  /// individual goats.
  final double? costPerGoatSnapshot;

  static const String sourceSupplier = 'supplier';
  static const String sourceFarm = 'farm';

  bool get isLotSale => lotDocId.isNotEmpty;

  /// Display id of the lot sold from: PUR-0007 -> LOT-0007. Derived (same
  /// rule as `TradingPurchase.lotId`) rather than stored, so it is right for
  /// every lot sale already saved. Empty for an individual-goat sale.
  String get lotDisplayId {
    if (!isLotSale) return '';
    final dash = lotDocId.indexOf('-');
    return dash < 0 ? lotDocId : 'LOT-${lotDocId.substring(dash + 1)}';
  }

  /// What goes under "Goat(s)" on a receipt: the goat ids for an
  /// individual-goat sale, "LOT-0007 - 5 goats" for a lot sale.
  String get goatsReceiptLabel {
    if (isLotSale) {
      return '$lotDisplayId - $lotQuantity goat${lotQuantity == 1 ? '' : 's'}';
    }
    return goatIds.isEmpty ? '-' : goatIds.join(', ');
  }

  /// How many goats this sale covers, for lot and individual-goat sales
  /// alike. Use this instead of `goatIds.length`.
  int get goatCount => isLotSale ? lotQuantity : goatIds.length;

  // ---------------------------------------------------------------------
  // CUSTOMER (Task 2.2)
  // ---------------------------------------------------------------------

  final String customerId;
  final String customerName;
  final String mobile;
  final String address;

  // ---------------------------------------------------------------------
  // SALE DETAILS (Task 2.4)
  // ---------------------------------------------------------------------

  /// Selling price/kg. For [statusWaitForDelivery], this is the price
  /// fixed at booking time — see [bookingPricePerKg] doc comment below
  /// for why that is tracked as a separate field instead of reusing
  /// this one when the final delivery is completed.
  final double sellingPricePerKg;

  final double sellingWeight;

  /// Per-KG sales: sellingPricePerKg * sellingWeight, summed across
  /// every goat in [goatIds]. Fixed-price sales: [fixedSalePrice].
  /// Never manually overridden, same rule as the Purchase wizard's
  /// Purchase Amount.
  final double totalSaleAmount;

  /// How this sale was priced — one of [pricingModeValues].
  ///
  /// - [pricingModePerKg]: total = weight x [sellingPricePerKg].
  /// - [pricingModeFixed]: one agreed price for the whole lot
  ///   ([fixedSalePrice]) that does NOT change with the weight.
  ///
  /// Records saved before fixed pricing existed have no such field and
  /// are read back as [pricingModePerKg], which is what they were.
  final String pricingMode;

  /// The agreed lump-sum price for every goat in this sale. Only set for
  /// [pricingModeFixed]; null for per-KG sales.
  ///
  /// For a fixed-price sale [sellingPricePerKg] (and [bookingPricePerKg])
  /// hold the equivalent rate (fixed price / weight) for reference only —
  /// nothing may multiply that rate by a weight to get money. Use
  /// [goatValueAtWeight] instead.
  final double? fixedSalePrice;

  final String deliveryType;

  // ---------------------------------------------------------------------
  // BRANCH A: DELIVER NOW (Task 3.1)
  // ---------------------------------------------------------------------

  /// Transportation charge collected from the customer for the transport
  /// team. Set when a Deliver Now sale is made, and for a Wait for
  /// Delivery sale when the pickup is completed (it is not known at
  /// booking time). Never revenue — see [billTransportCharges].
  final double? transportCost;
  final double? amountReceived;

  /// paymentStatus one of [paymentStatusValues].
  final String? paymentStatus;

  // ---------------------------------------------------------------------
  // BRANCH B: BOOKING / HOLDING (Task 3.2)
  // ---------------------------------------------------------------------

  final double? bookingAmount;

  /// Estimated holding days. Older bookings only — new bookings no longer
  /// ask for an estimate, because the days are counted from
  /// [holdingStartDate] to the delivery date when the delivery is
  /// completed.
  final int? holdingDays;
  final double? holdingChargePerDay;

  /// The day the goat's holding began (the booking day). Holding days are
  /// counted from here, this day included. Bookings made before this
  /// field existed fall back to their creation date — see [holdingStart].
  final DateTime? holdingStartDate;

  /// The delivery date the holding charges were counted up to (this day
  /// included). Set by the Complete Delivery action.
  final DateTime? holdingEndDate;

  /// Holding charges: [actualHoldingDays] x [holdingChargePerDay].
  /// Null until the delivery is completed — it is not known before then.
  final double? totalHoldingCharges;

  /// Holding days counted when the delivery was completed: start day and
  /// delivery day both included (booked 20 Sept, delivered 23 Sept = 4
  /// days). See [holdingDaysBetween].
  final int? actualHoldingDays;

  /// Set by the Complete Delivery action for Branch B: what the customer
  /// still owes at pickup — Goat Sale Amount + Holding Charges +
  /// Transportation - Booking Amount already paid.
  final double? finalAmountAfterHolding;

  final DateTime? deliveryCompletedAt;

  // ---------------------------------------------------------------------
  // BRANCH C: WAIT FOR DELIVERY (Task 3.3)
  // ---------------------------------------------------------------------

  /// Price/kg fixed at booking time. Kept separate from
  /// [sellingPricePerKg] so the "Complete Delivery" action can never
  /// accidentally re-price at the current market rate — it must always
  /// read this field, never today's price/kg. See the plan's Section 5
  /// note: this is flagged as the easiest thing in the phase to get
  /// backwards.
  final double? bookingPricePerKg;

  final double? bookingAdvanceAmount;

  /// Weight recorded at booking time (before the animal is picked up).
  final double? bookingWeight;

  /// Weight recorded at pickup, filled in by the Complete Delivery
  /// action. Final Price = pickupWeight * bookingPricePerKg (never the
  /// current rate) + transportation - bookingAdvanceAmount.
  final double? pickupWeight;

  /// Goat value (before any discount) worked out from [pickupWeight] when
  /// a Wait for Delivery or Booking / Holding sale was completed:
  /// agreed amount x pickup weight / booked weight (see
  /// [goatValueAtWeight]). Stored so the bill always shows the figure that
  /// was actually charged. Null on sales completed before weight-based
  /// pricing, which keep their old figures.
  final double? goatAmountAtPickup;
  final double? finalPriceAfterPickup;

  // ---------------------------------------------------------------------
  // BRANCH D: TRANSFER TO PALAI (Task 3.4)
  // ---------------------------------------------------------------------

  final DateTime? transferDate;
  final String? palaiPackage;
  final double? monthlyPalaiCharge;

  /// Set once the handoff into the Customer Palai module (a
  /// PalaiCustomer doc) is created — see SalesService.transferToPalai().
  final String? palaiCustomerId;

  // ---------------------------------------------------------------------
  // STATUS
  // ---------------------------------------------------------------------

  final String status;
  final DateTime? createdAt;

  // ---------------------------------------------------------------------
  // BALANCE PAYMENTS
  // ---------------------------------------------------------------------

  /// Payments collected after delivery, oldest first. Empty until the
  /// first one is received. See [SalePayment] and
  /// SalesService.receiveBalancePayment.
  final List<SalePayment> payments;

  /// Payments taken on an open booking. Their total is already inside the
  /// booking / advance amount; kept so each one can be listed.
  final List<({double amount, String method, DateTime? date})> advanceReceipts;

  /// How the initial payment (amount received / booking amount /
  /// advance) was made — Cash, UPI, Bank Transfer, ... Chosen in the
  /// Sell Goat form and used as the payment method of the Sold Goat
  /// Revenue entry for that money, so the Finance Cash / Online tracker
  /// is right. Later balance payments carry their own method in
  /// [SalePayment.method].
  final String? paymentMethod;

  /// True when the sale was made on credit: the customer did not pay the
  /// full amount and the unpaid part is their outstanding balance.
  ///
  /// Deliver Now and Transfer to Palai only set it when something is
  /// actually left unpaid at the sale. For Booking / Wait for Delivery the
  /// balance is not known until the delivery is completed, so the choice
  /// is kept as made and the unpaid balance after delivery is the credit.
  /// Either way the amount owed itself is never stored here: it is always
  /// worked out from the payments ([billBalanceDue]), so it can never go
  /// out of step with them.
  final bool onCredit;

  // ---------------------------------------------------------------------
  // DISCOUNT AND EXCESS ADVANCE
  // ---------------------------------------------------------------------

  /// Discount given on the goat amount (never on holding charges or
  /// transport). For a sale made now (Deliver Now, Booking, Palai, and a
  /// Wait for Delivery booking) [totalSaleAmount] is ALREADY the amount
  /// after this discount, so every reader of [totalSaleAmount] sees the net
  /// figure. For a completed Wait for Delivery pickup the goat value is
  /// worked out again from the pickup weight, so [billGoatSale] takes this
  /// discount off that figure instead. 0 when there is none.
  final double discount;

  /// Money received beyond what the customer owed that was kept as the
  /// customer's advance balance at delivery (see
  /// SalesService.completeBookingDelivery /
  /// completeWaitForDeliveryPickup). Null when there was none.
  final double? excessToAdvance;

  /// Money received beyond what the customer owed that was handed back at
  /// delivery (recorded as a Finance outflow). Null when there was none.
  final double? excessRefunded;

  /// Extra advance on this booking that was moved to another booking of
  /// the same customer at delivery (Wait for Delivery batch). Null when
  /// there was none. Like [excessToAdvance] and [excessRefunded] it is
  /// money received beyond this bill, so it is taken off the amount paid;
  /// the booking it went to carries it as a transfer payment line.
  final double? excessTransferred;

  /// Display ID(s) of the booking(s) that received [excessTransferred],
  /// joined with ", ". Empty when nothing was transferred.
  final String excessTransferredTo;

  const Sale({
    required this.id,
    required this.goatIds,
    required this.customerId,
    required this.customerName,
    required this.mobile,
    required this.address,
    required this.sellingPricePerKg,
    required this.sellingWeight,
    required this.totalSaleAmount,
    required this.deliveryType,
    required this.status,
    this.pricingMode = pricingModePerKg,
    this.fixedSalePrice,
    this.transportCost,
    this.amountReceived,
    this.paymentStatus,
    this.bookingAmount,
    this.holdingDays,
    this.holdingChargePerDay,
    this.holdingStartDate,
    this.holdingEndDate,
    this.totalHoldingCharges,
    this.actualHoldingDays,
    this.finalAmountAfterHolding,
    this.deliveryCompletedAt,
    this.bookingPricePerKg,
    this.bookingAdvanceAmount,
    this.bookingWeight,
    this.pickupWeight,
    this.goatAmountAtPickup,
    this.finalPriceAfterPickup,
    this.transferDate,
    this.palaiPackage,
    this.monthlyPalaiCharge,
    this.palaiCustomerId,
    this.createdAt,
    this.payments = const [],
    this.advanceReceipts = const [],
    this.paymentMethod,
    this.onCredit = false,
    this.discount = 0,
    this.excessToAdvance,
    this.excessRefunded,
    this.excessTransferred,
    this.excessTransferredTo = '',
    this.lotDocId = '',
    this.lotQuantity = 0,
    this.sourceLocation = '',
    this.farmHandoverQty = 0,
    this.costPerGoatSnapshot,
  });

  // ---------------------------------------------------------------------
  // CONSTANTS
  // ---------------------------------------------------------------------

  static const String deliveryTypeDeliverNow = 'DeliverNow';
  static const String deliveryTypeBooking = 'Booking';
  static const String deliveryTypeWaitForDelivery = 'WaitForDelivery';
  static const String deliveryTypePalai = 'Palai';

  static const List<String> deliveryTypeValues = [
    deliveryTypeDeliverNow,
    deliveryTypeBooking,
    deliveryTypeWaitForDelivery,
    deliveryTypePalai,
  ];

  static const String pricingModePerKg = 'per_kg';
  static const String pricingModeFixed = 'fixed';

  static const List<String> pricingModeValues = [
    pricingModePerKg,
    pricingModeFixed,
  ];

  static const String paymentStatusPaid = 'Paid';
  static const String paymentStatusPartial = 'Partial';
  static const String paymentStatusPending = 'Pending';

  static const List<String> paymentStatusValues = [
    paymentStatusPaid,
    paymentStatusPartial,
    paymentStatusPending,
  ];

  // Sale-record status (distinct from Goat.currentStatus, which mirrors
  // this per-goat). Kept as plain strings, one per branch's lifecycle.
  static const String statusSold = 'Sold';
  static const String statusBooked = 'Booked';
  static const String statusDeliveryCompleted = 'DeliveryCompleted';
  static const String statusWaitForDelivery = 'WaitForDelivery';
  static const String statusPickupCompleted = 'PickupCompleted';
  static const String statusTransferredToPalai = 'TransferredToPalai';

  // ---------------------------------------------------------------------
  // HELPERS
  // ---------------------------------------------------------------------

  bool get isDeliverNow => deliveryType == deliveryTypeDeliverNow;

  bool get isBooking => deliveryType == deliveryTypeBooking;

  bool get isWaitForDelivery => deliveryType == deliveryTypeWaitForDelivery;

  bool get isPalaiTransfer => deliveryType == deliveryTypePalai;

  bool get isMultiGoat => goatCount > 1;

  /// The day the sale was made (the order / booking was taken).
  ///
  /// This is the date to show for a sale everywhere a "sale date" is
  /// wanted — the Receivables list, the receipt, booking lists. It is
  /// deliberately NOT the delivery day: a Wait for Delivery / Booking
  /// sale is delivered later, and delivering it must never move its sale
  /// date to "today". Never falls back to DateTime.now(); null just
  /// means the date is not known yet (e.g. the server timestamp of a
  /// just-saved sale has not come back), and callers show nothing.
  DateTime? get saleDate => createdAt ?? holdingStartDate ?? transferDate;

  /// The day the goat(s) were actually handed over, when that is known
  /// and different in kind from [saleDate] (Booking / Wait for Delivery
  /// completed later). Null for a sale that is not delivered yet.
  DateTime? get deliveredOn => deliveryCompletedAt ?? holdingEndDate;

  /// The first day of a Booking's holding: the saved start date, or the
  /// day the sale was created for bookings saved before that date was
  /// stored.
  DateTime get holdingStart => holdingStartDate ?? createdAt ?? DateTime.now();

  /// Holding days from [start] to [end], BOTH days counted: booked on the
  /// 20th and delivered on the 23rd = 20, 21, 22, 23 = 4 days. Booked and
  /// delivered on the same day = 1 day. Only the calendar day matters,
  /// not the time. Returns 0 if [end] is before [start].
  static int holdingDaysBetween(DateTime start, DateTime end) {
    final from = DateTime.utc(start.year, start.month, start.day);
    final to = DateTime.utc(end.year, end.month, end.day);

    if (to.isBefore(from)) return 0;

    return to.difference(from).inDays + 1;
  }

  @override
  bool operator ==(Object other) => other is Sale && other.id == id;

  @override
  int get hashCode => id.hashCode;

  // ---------------------------------------------------------------------
  // CUSTOMER BILL (used by the Sale Receipt screen and PDF)
  // ---------------------------------------------------------------------
  //
  //   Goat Sale              ₹20,000
  //   Holding Charges           ₹500   (Booking only)
  //   Transportation          ₹1,000   (Deliver Now, Booking once
  //                                     delivered, and Wait for
  //                                     Delivery once picked up)
  //   ------------------------------
  //   Customer Total         ₹21,500
  //
  // Transportation is collected from the customer but passed on to the
  // transport team, so it is part of what the customer pays
  // ([billCustomerTotal]) and is NOT farm revenue. Sold Goat Revenue is
  // Customer Total - Transportation = Goat Sale + Holding Charges, and it
  // is recorded as the customer's money is received (see "FINANCE
  // REVENUE" below and SalesService._recordSaleReceiptRevenue).
  //
  // These getters deliberately do not read [finalAmountAfterHolding] or
  // [finalPriceAfterPickup]: SalesService stores both as the REMAINING
  // balance (already net of the booking amount / advance). Using them as
  // the gross total and then subtracting the amount paid again would
  // understate what is still owed, so the gross total is rebuilt here
  // from its parts.

  /// True once a Wait for Delivery sale has been picked up and its pickup
  /// weight recorded.
  bool get hasPickupSettlement =>
      isWaitForDelivery &&
          status == statusPickupCompleted &&
          pickupWeight != null;

  /// True once a Booking / Holding sale has been delivered (the holding
  /// charges and any transportation charge are settled at that point).
  bool get hasBookingDeliverySettlement =>
      isBooking && status == statusDeliveryCompleted;

  /// Goat sale value on the bill.
  ///
  /// Normally [totalSaleAmount]. Once a Wait for Delivery or Booking /
  /// Holding sale is completed with weight-based pricing, it is the goat
  /// value saved at completion ([goatAmountAtPickup]) less the discount.
  /// Wait for Delivery pickups saved before that keep their old figure
  /// (pickup weight x the booking-time rate, or the fixed price). Note
  /// that for Wait for Delivery [totalSaleAmount] itself keeps the
  /// booking-weight value.
  double get billGoatSale {
    final atPickup = goatAmountAtPickup;

    if (atPickup != null &&
        (hasPickupSettlement || hasBookingDeliverySettlement)) {
      return _nonNegative(atPickup - appliedDiscount);
    }

    return hasPickupSettlement
        ? _nonNegative(
      _legacyGoatValueAtWeight(pickupWeight!) - appliedDiscount,
    )
        : _round2(totalSaleAmount);
  }

  /// Discount on the bill, never negative.
  double get appliedDiscount => _nonNegative(discount);

  /// Goat value before the discount: what the receipt shows as the goat
  /// amount, with the discount listed under it.
  double get billGoatSaleBeforeDiscount =>
      _round2(billGoatSale + appliedDiscount);

  /// Money kept as advance or handed back because the customer had paid
  /// more than the final bill (see [excessToAdvance], [excessRefunded]).
  double get billExcessAdjusted => _nonNegative(
    (excessToAdvance ?? 0) + (excessRefunded ?? 0) + (excessTransferred ?? 0),
  );

  /// True when the goats were sold for one agreed price instead of a
  /// price per KG.
  bool get isFixedPrice => pricingMode == pricingModeFixed;

  // ---------------------------------------------------------------------
  // WEIGHT-BASED PRICE (Wait for Delivery and Booking / Holding)
  // ---------------------------------------------------------------------
  //
  // The amount agreed when the goats were booked is locked as a price per
  // KG, and the goats are charged for what they weigh when they are
  // handed over — up or down:
  //
  //   Locked rate = agreed amount / booked weight
  //   Goat value  = agreed amount x pickup weight / booked weight
  //
  //   Booked 100 kg for ₹45,000  -> ₹450/kg locked
  //   Picked up at 110 kg        -> ₹49,500
  //   Picked up at  95 kg        -> ₹42,750
  //
  // A fixed-price deal is converted the same way. Discounts, holding
  // charges, transport and the advance / booking amount are then applied
  // exactly as before.

  /// Total weight recorded when the goats were sold / booked.
  double get bookedWeightTotal => _nonNegative(bookingWeight ?? sellingWeight);

  /// The goat amount agreed at booking, before any discount.
  double get agreedGoatAmount {
    if (isFixedPrice) {
      return _round2(fixedSalePrice ?? (totalSaleAmount + appliedDiscount));
    }

    return _round2(
      bookedWeightTotal * (bookingPricePerKg ?? sellingPricePerKg),
    );
  }

  /// The locked price per KG (agreed amount / booked weight), rounded for
  /// display. 0 when no weight was recorded. Money is always worked out
  /// with [goatValueAtWeight], never by multiplying this rounded rate.
  double get lockedRatePerKg {
    final booked = bookedWeightTotal;
    if (booked <= 0) return 0;

    return isFixedPrice
        ? _round2(agreedGoatAmount / booked)
        : _round2(bookingPricePerKg ?? sellingPricePerKg);
  }

  /// What the goats are worth if weighed in at [weight] (before any
  /// discount): agreed amount x [weight] / booked weight. Per-KG deals
  /// come to [weight] x the booking-time rate (never today's rate). When
  /// no booked weight was recorded the agreed amount is used as it is.
  double goatValueAtWeight(double weight) {
    if (!isFixedPrice) {
      return _round2(weight * (bookingPricePerKg ?? sellingPricePerKg));
    }

    final booked = bookedWeightTotal;
    if (booked <= 0 || weight <= 0) return agreedGoatAmount;

    return _round2(agreedGoatAmount * weight / booked);
  }

  /// True for a completed Wait for Delivery / Booking sale charged by its
  /// pickup weight (the bill then shows booked weight, pickup weight and
  /// the locked rate).
  bool get isWeightRepriced =>
      goatAmountAtPickup != null &&
          pickupWeight != null &&
          (hasPickupSettlement || hasBookingDeliverySettlement);

  /// Booking / Holding goat amount after the booking discount: repriced by
  /// [pickupWeight] when one is given ([goatValueAtWeight] less the
  /// booking discount), otherwise the booked [totalSaleAmount].
  double bookingGoatAmountAt(double? pickupWeight) {
    if (pickupWeight == null) return _round2(totalSaleAmount);

    return _nonNegative(goatValueAtWeight(pickupWeight) - appliedDiscount);
  }

  /// The pre-weight-pricing rule, kept only so Wait for Delivery pickups
  /// saved before [goatAmountAtPickup] existed show their old figures:
  /// a fixed price never changed with the weight.
  double _legacyGoatValueAtWeight(double weight) {
    if (isFixedPrice) {
      return _round2(fixedSalePrice ?? totalSaleAmount);
    }

    return _round2(weight * (bookingPricePerKg ?? sellingPricePerKg));
  }

  /// Holding charges on the bill. Booking sales only; 0 otherwise.
  double get billHoldingCharges =>
      isBooking ? _nonNegative(totalHoldingCharges ?? 0) : 0.0;

  /// Transportation charge collected from the customer for the transport
  /// team. 0 when there is none.
  ///
  /// Deliver Now sales carry a transportation charge, and so does a Wait
  /// for Delivery sale once its pickup is completed (the charge is entered
  /// at pickup, see [hasPickupSettlement]) and a Booking / Holding sale
  /// once its delivery is completed (entered at delivery, see
  /// [hasBookingDeliverySettlement]). Transfer to Palai never does, so
  /// this is always 0 for it — even if an older record happens to have a
  /// `transportCost` stored on it. A Booking or Wait for Delivery that is
  /// still open has not been handed over yet, so it has none.
  double get billTransportCharges =>
      (isDeliverNow || hasPickupSettlement || hasBookingDeliverySettlement)
          ? _nonNegative(transportCost ?? 0)
          : 0.0;

  /// Goat Sale + Holding Charges + Transportation.
  double get billCustomerTotal =>
      _round2(billGoatSale + billHoldingCharges + billTransportCharges);

  /// Money received when the sale was made: amount received (Deliver
  /// Now), booking amount (Booking) or advance (Wait for Delivery).
  double get billInitialPayment {
    if (isDeliverNow) return _nonNegative(amountReceived ?? 0);
    if (isBooking) return _nonNegative(bookingAmount ?? 0);
    if (isWaitForDelivery) return _nonNegative(bookingAdvanceAmount ?? 0);

    // Transfer to Palai: what was paid toward the goat's price. Transfers
    // saved before this was asked for have no amount, so nothing is
    // claimed as received for them.
    if (isPalaiTransfer) return _nonNegative(amountReceived ?? 0);

    return 0.0;
  }

  /// Receipt label for [billInitialPayment].
  String get billInitialPaymentLabel {
    if (isBooking) return 'Booking Amount Paid';
    if (isWaitForDelivery) return 'Advance Paid';

    return 'Amount Received';
  }

  /// Sum of the balance payments collected after delivery. Voided
  /// payments are skipped, so every figure built on this (amount paid,
  /// balance due, revenue received, customer credit, lot totals) drops
  /// back when a payment is voided.
  double get billBalancePayments => _nonNegative(
    payments.fold<double>(0.0, (sum, p) => p.voided ? sum : sum + p.amount),
  );

  /// Position (in [payments]) of the newest payment that is not voided,
  /// or -1 when there is none. Only this one can be voided, so the
  /// revenue split of earlier payments is never disturbed.
  int get latestActivePaymentIndex {
    for (var i = payments.length - 1; i >= 0; i--) {
      if (!payments[i].voided) return i;
    }

    return -1;
  }

  /// Everything received so far: the initial payment plus any balance
  /// payments collected after delivery.
  ///
  /// Anything received beyond the final bill that was then kept as the
  /// customer's advance or refunded is taken off, so the paid amount never
  /// goes above what the bill came to.
  double get billAmountPaid => _nonNegative(
    billInitialPayment + billBalancePayments - billExcessAdjusted,
  );

  /// Customer Total - Amount Paid. Never negative.
  double get billBalanceDue => _nonNegative(billCustomerTotal - billAmountPaid);

  /// True once the goat(s) have actually left the farm: a Deliver Now
  /// sale, a completed Booking delivery, or a completed Wait for
  /// Delivery pickup.
  ///
  /// A goat transferred to Palai has also left the sale: the customer
  /// owns it and it is only boarded here.
  bool get isDelivered =>
      status == statusSold ||
          status == statusDeliveryCompleted ||
          status == statusPickupCompleted ||
          status == statusTransferredToPalai;

  /// True for a Transfer to Palai sale saved before the goat's price
  /// payment was asked for. Nothing was recorded as received for it, so it
  /// is not treated as a debt the customer owes.
  bool get _isUntrackedPalaiTransfer =>
      isPalaiTransfer && amountReceived == null;

  /// A balance can be collected only after delivery, and only while
  /// something is still owed.
  bool get canCollectBalance =>
      isDelivered && !_isUntrackedPalaiTransfer && billBalanceDue > 0;

  // ---------------------------------------------------------------------
  // FINANCE REVENUE (Sold Goat Revenue)
  // ---------------------------------------------------------------------
  //
  // Finance works on money RECEIVED (Net Cash Flow, the Cash / Online
  // tracker, Palai payments), so Sold Goat Revenue is recorded as the
  // customer's money comes in rather than the whole sale up front. Each
  // receipt is its own Finance entry, linked to the sale by saleId.
  //
  // Transportation is the LAST part of the bill to be settled and is
  // never revenue (it is paid on to the transport team). So money
  // received counts as revenue until Goat Sale + Holding Charges is
  // covered; anything beyond that is transportation.
  //
  //   Bill: Goat Sale 20,000 + Holding 500 + Transportation 1,000
  //         = Customer Total 21,500
  //
  //   Paid  5,000  -> revenue  5,000
  //   Paid 20,500  -> revenue 20,500
  //   Paid 21,500  -> revenue 20,500  (the last 1,000 is transportation)

  /// The part of the bill that is farm revenue: Goat Sale + Holding
  /// Charges (everything except transportation).
  double get billRevenueTotal => _round2(billGoatSale + billHoldingCharges);

  /// Revenue earned so far from the money received so far.
  double get billRevenueReceived =>
      revenueFromPaid(paid: billAmountPaid, revenueTotal: billRevenueTotal);

  /// How much of [paid] counts as revenue given the sale's
  /// [revenueTotal] (Goat Sale + Holding Charges). Money past that is
  /// transportation, not revenue.
  static double revenueFromPaid({
    required double paid,
    required double revenueTotal,
  }) {
    final received = _nonNegative(paid);
    final cap = _nonNegative(revenueTotal);

    return received < cap ? received : cap;
  }

  /// Public form of the money rounding below, for code that adds several
  /// sales' balances together (see CustomerCredit).
  static double roundMoney(double value) => _round2(value);

  /// Rounds to 2 decimals so floating-point drift (e.g.
  /// 27456.000000000004) never shows up in a figure or flips "PAID" to
  /// "PARTIALLY PAID". Same rounding as SaleDraft.round2.
  static double _round2(double value) {
    if (value.isNaN || value.isInfinite) return 0;

    final nudge = value >= 0 ? 1e-9 : -1e-9;

    return ((value + nudge) * 100).roundToDouble() / 100;
  }

  /// Never negative and never `-0.0` (which would print as "-₹0.00").
  static double _nonNegative(double value) {
    final rounded = _round2(value);

    return rounded <= 0 ? 0.0 : rounded;
  }

  // ---------------------------------------------------------------------
  // FIRESTORE
  // ---------------------------------------------------------------------

  factory Sale.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};

    DateTime? dateFrom(String key) {
      final value = data[key];

      if (value is Timestamp) {
        return value.toDate();
      }

      if (value is DateTime) {
        return value;
      }

      return null;
    }

    double numFrom(String key) {
      final value = data[key];

      if (value is num) {
        return value.toDouble();
      }

      return double.tryParse(value?.toString() ?? '') ?? 0.0;
    }

    double? nullableNumFrom(String key) {
      if (!data.containsKey(key) || data[key] == null) {
        return null;
      }

      return numFrom(key);
    }

    int? nullableIntFrom(String key) {
      final value = data[key];

      if (value == null) {
        return null;
      }

      if (value is num) {
        return value.toInt();
      }

      return int.tryParse(value.toString());
    }

    return Sale(
      id: doc.id,

      goatIds:
      (data['goatIds'] as List?)?.map((e) => e.toString()).toList() ??
          const [],

      customerId: (data['customerId'] ?? '').toString(),

      customerName: (data['customerName'] ?? '').toString(),

      mobile: (data['mobile'] ?? '').toString(),

      address: (data['address'] ?? '').toString(),

      sellingPricePerKg: numFrom('sellingPricePerKg'),

      sellingWeight: numFrom('sellingWeight'),

      totalSaleAmount: numFrom('totalSaleAmount'),

      deliveryType: (data['deliveryType'] ?? '').toString(),

      status: (data['status'] ?? '').toString(),

      // Missing on records saved before fixed pricing -> per KG.
      pricingMode: data['pricingMode'] == pricingModeFixed
          ? pricingModeFixed
          : pricingModePerKg,
      fixedSalePrice: nullableNumFrom('fixedSalePrice'),

      transportCost: nullableNumFrom('transportCost'),
      amountReceived: nullableNumFrom('amountReceived'),
      paymentStatus: data['paymentStatus'] as String?,

      bookingAmount: nullableNumFrom('bookingAmount'),
      holdingDays: nullableIntFrom('holdingDays'),
      holdingChargePerDay: nullableNumFrom('holdingChargePerDay'),
      holdingStartDate: dateFrom('holdingStartDate'),
      holdingEndDate: dateFrom('holdingEndDate'),
      totalHoldingCharges: nullableNumFrom('totalHoldingCharges'),
      actualHoldingDays: nullableIntFrom('actualHoldingDays'),
      finalAmountAfterHolding: nullableNumFrom('finalAmountAfterHolding'),
      deliveryCompletedAt: dateFrom('deliveryCompletedAt'),

      bookingPricePerKg: nullableNumFrom('bookingPricePerKg'),
      bookingAdvanceAmount: nullableNumFrom('bookingAdvanceAmount'),
      bookingWeight: nullableNumFrom('bookingWeight'),
      pickupWeight: nullableNumFrom('pickupWeight'),
      goatAmountAtPickup: nullableNumFrom('goatAmountAtPickup'),
      finalPriceAfterPickup: nullableNumFrom('finalPriceAfterPickup'),

      transferDate: dateFrom('transferDate'),
      palaiPackage: data['palaiPackage'] as String?,
      monthlyPalaiCharge: nullableNumFrom('monthlyPalaiCharge'),
      palaiCustomerId: data['palaiCustomerId'] as String?,

      createdAt: dateFrom('createdAt'),

      paymentMethod: data['paymentMethod'] as String?,

      onCredit: data['onCredit'] == true,

      discount: numFrom('discount'),
      excessToAdvance: nullableNumFrom('excessToAdvance'),
      excessRefunded: nullableNumFrom('excessRefunded'),
      excessTransferred: nullableNumFrom('excessTransferred'),
      excessTransferredTo: (data['excessTransferredTo'] ?? '').toString(),

      lotDocId: (data['lotId'] ?? '').toString(),
      lotQuantity: nullableIntFrom('lotQuantity') ?? 0,
      sourceLocation: (data['sourceLocation'] ?? '').toString(),
      farmHandoverQty: nullableIntFrom('farmHandoverQty') ?? 0,
      costPerGoatSnapshot: nullableNumFrom('costPerGoatSnapshot'),

      advanceReceipts: [
        for (final r in (data['advanceReceipts'] as List?) ?? const [])
          if (r is Map)
            (
            amount: (r['amount'] as num?)?.toDouble() ?? 0,
            method: (r['method'] ?? '').toString(),
            date: (r['date'] as Timestamp?)?.toDate(),
            ),
      ],
      payments:
      (data['payments'] as List?)
          ?.whereType<Map>()
          .map((e) => SalePayment.fromMap(Map<String, dynamic>.from(e)))
          .toList() ??
          const [],
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'goatIds': goatIds,
      'customerId': customerId,
      'customerName': customerName.trim(),
      'mobile': mobile.trim(),
      'address': address.trim(),
      'sellingPricePerKg': sellingPricePerKg,
      'sellingWeight': sellingWeight,
      'totalSaleAmount': totalSaleAmount,
      'pricingMode': pricingMode,
      'deliveryType': deliveryType,
      'status': status,
    };

    void putIfNotNull(String key, dynamic value) {
      if (value == null) return;

      if (value is DateTime) {
        map[key] = Timestamp.fromDate(value);
        return;
      }

      map[key] = value;
    }

    putIfNotNull('fixedSalePrice', fixedSalePrice);

    putIfNotNull('transportCost', transportCost);
    putIfNotNull('amountReceived', amountReceived);
    putIfNotNull('paymentStatus', paymentStatus);

    putIfNotNull('bookingAmount', bookingAmount);
    putIfNotNull('holdingDays', holdingDays);
    putIfNotNull('holdingChargePerDay', holdingChargePerDay);
    putIfNotNull('holdingStartDate', holdingStartDate);
    putIfNotNull('holdingEndDate', holdingEndDate);
    putIfNotNull('totalHoldingCharges', totalHoldingCharges);
    putIfNotNull('actualHoldingDays', actualHoldingDays);
    putIfNotNull('finalAmountAfterHolding', finalAmountAfterHolding);
    putIfNotNull('deliveryCompletedAt', deliveryCompletedAt);

    putIfNotNull('bookingPricePerKg', bookingPricePerKg);
    putIfNotNull('bookingAdvanceAmount', bookingAdvanceAmount);
    putIfNotNull('bookingWeight', bookingWeight);
    putIfNotNull('pickupWeight', pickupWeight);
    putIfNotNull('goatAmountAtPickup', goatAmountAtPickup);
    putIfNotNull('finalPriceAfterPickup', finalPriceAfterPickup);

    putIfNotNull('transferDate', transferDate);
    putIfNotNull('palaiPackage', palaiPackage);
    putIfNotNull('monthlyPalaiCharge', monthlyPalaiCharge);
    putIfNotNull('palaiCustomerId', palaiCustomerId);
    putIfNotNull('paymentMethod', paymentMethod);

    if (onCredit) {
      map['onCredit'] = true;
    }

    if (discount > 0) {
      map['discount'] = discount;
    }

    putIfNotNull('excessToAdvance', excessToAdvance);
    putIfNotNull('excessRefunded', excessRefunded);
    putIfNotNull('excessTransferred', excessTransferred);

    if (excessTransferredTo.trim().isNotEmpty) {
      map['excessTransferredTo'] = excessTransferredTo.trim();
    }

    if (isLotSale) {
      map['lotId'] = lotDocId;
      map['lotQuantity'] = lotQuantity;
      map['sourceLocation'] = sourceLocation;
      if (farmHandoverQty > 0) map['farmHandoverQty'] = farmHandoverQty;
      putIfNotNull('costPerGoatSnapshot', costPerGoatSnapshot);
    }

    if (payments.isNotEmpty) {
      map['payments'] = payments.map((p) => p.toMap()).toList();
    }

    return map;
  }
}