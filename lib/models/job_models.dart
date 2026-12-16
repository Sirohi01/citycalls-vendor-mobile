// Mirrors citycalls-api's ServiceRequest shape (serviceRequests.model.ts),
// as scoped for this app by GET /service-requests?assigneeId=&status_in=
// (the technician's own jobs only — enforced server-side, not just a client
// filter). Independently maintained from citycalls-customer-mobile's copy —
// no shared package between the two Flutter apps.

const _statusLabels = {
  'ASSIGNED_TO_EMPLOYEE': 'New — Awaiting Response',
  'ASSIGNED_TO_VENDOR': 'New — Awaiting Response',
  'ASSIGNED_TO_TEAM': 'New — Awaiting Response',
  'OUTSOURCED': 'New — Awaiting Response',
  'ACCEPTED': 'Accepted',
  'APPOINTMENT_SCHEDULED': 'Appointment Scheduled',
  'RESCHEDULED': 'Rescheduled',
  'CUSTOMER_UNAVAILABLE': 'Customer Unavailable',
  'TECHNICIAN_EN_ROUTE': 'On The Way',
  'TECHNICIAN_ARRIVED': 'Arrived',
  'INSPECTION_STARTED': 'Inspection In Progress',
  'INSPECTION_COMPLETED': 'Inspection Completed',
  'ESTIMATE_PENDING': 'Preparing Estimate',
  'ESTIMATE_SHARED': 'Estimate Shared',
  'AWAITING_CUSTOMER_APPROVAL': 'Awaiting Customer Approval',
  'ESTIMATE_APPROVED': 'Estimate Approved',
  'ESTIMATE_REJECTED': 'Estimate Rejected',
  'PARTS_PENDING': 'Waiting For Parts',
  'WORK_STARTED': 'Work Started',
  'WORK_IN_PROGRESS': 'Work In Progress',
  'ON_HOLD': 'On Hold',
  'SERVICE_COMPLETED': 'Service Completed',
  'CUSTOMER_CONFIRMATION_PENDING': 'Awaiting Customer Confirmation',
  'PAYMENT_PENDING': 'Payment Pending',
  'PARTIALLY_PAID': 'Partially Paid',
  'PAID': 'Paid',
  'CLOSED': 'Closed',
  'REASSIGNMENT_REQUIRED': 'Reassignment Required',
  'CANCELLED': 'Cancelled',
};
String jobStatusLabel(String status) =>
    _statusLabels[status] ?? status.replaceAll('_', ' ');

class PartEntry {
  final String? partId;
  final String name;
  final int qty;
  final double unitPrice;

  PartEntry(
      {this.partId,
      required this.name,
      required this.qty,
      required this.unitPrice});

  double get total => qty * unitPrice;
}

// Jobs with nothing left for the technician to do. SERVICE_COMPLETED →
// CUSTOMER_CONFIRMATION_PENDING → PAYMENT_PENDING still need the technician
// (send for confirmation, collect payment), so they stay in My Jobs rather
// than disappearing into History before the money is collected.
const _completedJobStatuses = {
  'PAID',
  'CLOSED',
  'CANCELLED',
  'REASSIGNMENT_REQUIRED',
};
bool isCompletedJobStatus(String status) =>
    _completedJobStatuses.contains(status);

class JobSummary {
  final String id;
  final String? vendorTechnicianUserId;
  final String number;
  final String status;
  final String priority;
  final String? serviceName;
  final String? customerName;
  final String? customerMobile;
  final String city;
  final DateTime? scheduledDate;
  final String? scheduledSlot;
  final DateTime? slaDueAt;

  JobSummary({
    required this.id,
    this.vendorTechnicianUserId,
    required this.number,
    required this.status,
    required this.priority,
    this.serviceName,
    this.customerName,
    this.customerMobile,
    required this.city,
    this.scheduledDate,
    this.scheduledSlot,
    this.slaDueAt,
  });

  factory JobSummary.fromJson(Map<String, dynamic> json) {
    final customer = json['customer'] as Map<String, dynamic>?;
    final service = json['service'] as Map<String, dynamic>?;
    final address = json['addressSnapshot'] as Map<String, dynamic>?;
    final sla = json['sla'] as Map<String, dynamic>?;
    return JobSummary(
      id: json['_id'] as String,
      vendorTechnicianUserId: json['vendorTechnicianUserId'] as String?,
      number: json['number'] as String,
      status: json['status'] as String,
      priority: json['priority'] as String? ?? 'NORMAL',
      serviceName: service?['name'] as String?,
      customerName: customer?['name'] as String?,
      customerMobile: customer?['mobile'] as String?,
      city: address?['city'] as String? ?? '',
      scheduledDate: json['scheduledDate'] != null
          ? DateTime.tryParse(json['scheduledDate'] as String)
          : null,
      scheduledSlot: json['scheduledSlot'] as String?,
      slaDueAt: sla?['dueAt'] != null
          ? DateTime.tryParse(sla!['dueAt'] as String)
          : null,
    );
  }
}

class CustomerProductInfo {
  final String? brand;
  final String? productType;
  final String? modelNumber;
  final DateTime? warrantyExpiresAt;

  CustomerProductInfo(
      {this.brand, this.productType, this.modelNumber, this.warrantyExpiresAt});

  bool get isUnderWarranty =>
      warrantyExpiresAt != null && warrantyExpiresAt!.isAfter(DateTime.now());

  factory CustomerProductInfo.fromJson(Map<String, dynamic> json) {
    return CustomerProductInfo(
      brand: json['brand'] as String?,
      productType: json['productType'] as String?,
      modelNumber: json['modelNumber'] as String?,
      warrantyExpiresAt: json['warrantyExpiresAt'] != null
          ? DateTime.tryParse(json['warrantyExpiresAt'] as String)
          : null,
    );
  }
}

class MasterOption {
  final String id;
  final String label;
  final String? repairCategory;

  MasterOption({required this.id, required this.label, this.repairCategory});

  factory MasterOption.fromJson(Map<String, dynamic> json) {
    final meta = json['meta'] as Map<String, dynamic>?;
    return MasterOption(
      id: json['_id'] as String,
      label: json['label'] as String,
      repairCategory: meta?['repairCategory'] as String?,
    );
  }
}

class ServiceDiagnostics {
  final List<MasterOption> symptoms;
  final List<MasterOption> defects;
  final List<MasterOption> solutionTypes;

  ServiceDiagnostics(
      {required this.symptoms,
      required this.defects,
      required this.solutionTypes});

  factory ServiceDiagnostics.fromJson(Map<String, dynamic> json) {
    List<MasterOption> parse(String key) => ((json[key] as List?) ?? [])
        .map((m) => MasterOption.fromJson(m as Map<String, dynamic>))
        .toList();
    return ServiceDiagnostics(
      symptoms: parse('symptoms'),
      defects: parse('defects'),
      solutionTypes: parse('solutionTypes'),
    );
  }
}

class JobDetail {
  final String? vendorTechnicianUserId;
  final List<String> mandatoryChecklist;
  final Map<String, dynamic>? bookingPrice;
  bool get hasAgreedPrice =>
      bookingPrice != null && bookingPrice!['mode'] != 'ESTIMATE';
  double get agreedTotal => (bookingPrice?['total'] as num?)?.toDouble() ?? 0;
  String get priceDescription => bookingPrice?['mode'] == 'HOURLY'
      ? '₹${bookingPrice?['unitPrice']} / hr × ${bookingPrice?['hours']} hours × ${bookingPrice?['helpers']} helpers'
      : 'Fixed service price';
  final String id;
  final String number;
  final String? serviceId;
  final String status;
  final String priority;
  final String? serviceName;
  final String? customerName;
  final String? customerMobile;
  final String customerId;
  final String branchId;
  final String addressLine;
  // The booking's map pin, if the customer picked one (or the older
  // "Map: lat, lng" landmark text). Drives the job map and navigation.
  final double? destinationLat;
  final double? destinationLng;
  bool get hasDestination => destinationLat != null && destinationLng != null;
  final List<String> symptoms;
  final String? notes;
  final List<String> images;
  final DateTime? scheduledDate;
  final String? scheduledSlot;
  final DateTime? slaDueAt;
  final CustomerProductInfo? product;

  JobDetail({
    this.vendorTechnicianUserId,
    this.mandatoryChecklist = const [],
    this.bookingPrice,
    required this.id,
    required this.number,
    this.serviceId,
    required this.status,
    required this.priority,
    this.serviceName,
    this.customerName,
    this.customerMobile,
    required this.customerId,
    required this.branchId,
    required this.addressLine,
    this.destinationLat,
    this.destinationLng,
    required this.symptoms,
    this.notes,
    required this.images,
    this.scheduledDate,
    this.scheduledSlot,
    this.slaDueAt,
    this.product,
  });

  factory JobDetail.fromJson(Map<String, dynamic> json) {
    final customer = json['customer'] as Map<String, dynamic>?;
    final service = json['service'] as Map<String, dynamic>?;
    final address = json['addressSnapshot'] as Map<String, dynamic>?;
    final sla = json['sla'] as Map<String, dynamic>?;
    final product = json['customerProduct'] as Map<String, dynamic>?;
    final destination = addressPin(address);
    // The coordinates are shown as a map pin, not as text in the address.
    final landmark = (address?['landmark'] as String?)
        ?.replaceAll(_mapPinText, '')
        .replaceAll(RegExp(r'^[\s,.;]+|[\s,.;]+$'), '');
    final addressParts = [
      address?['line1'],
      address?['line2'],
      landmark,
      address?['city'],
      address?['state'],
      address?['pinCode']
    ].where((s) => s != null && (s as String).isNotEmpty).join(', ');
    return JobDetail(
      mandatoryChecklist:
          (service?['mandatoryChecklist'] as List? ?? []).cast<String>(),
      vendorTechnicianUserId: json['vendorTechnicianUserId'] as String?,
      bookingPrice: json['bookingPrice'] as Map<String, dynamic>?,
      id: json['_id'] as String,
      number: json['number'] as String,
      serviceId: service?['_id'] as String?,
      status: json['status'] as String,
      priority: json['priority'] as String? ?? 'NORMAL',
      serviceName: service?['name'] as String?,
      customerName: customer?['name'] as String?,
      customerMobile: customer?['mobile'] as String?,
      // branchId is optional on the API model — a job dispatched straight
      // to a vendor can have none, and a hard cast here crashed Job Detail.
      customerId: json['customerId'] as String? ?? '',
      branchId: json['branchId'] as String? ?? '',
      addressLine: addressParts,
      destinationLat: destination?.$1,
      destinationLng: destination?.$2,
      symptoms: (json['symptoms'] as List? ?? []).cast<String>(),
      notes: json['notes'] as String?,
      images: (json['images'] as List? ?? []).cast<String>(),
      scheduledDate: json['scheduledDate'] != null
          ? DateTime.tryParse(json['scheduledDate'] as String)
          : null,
      scheduledSlot: json['scheduledSlot'] as String?,
      slaDueAt: sla?['dueAt'] != null
          ? DateTime.tryParse(sla!['dueAt'] as String)
          : null,
      product: product != null ? CustomerProductInfo.fromJson(product) : null,
    );
  }
}

final _mapPinText =
    RegExp(r'Map:\s*(-?\d{1,2}(?:\.\d+)?)\s*,\s*(-?\d{1,3}(?:\.\d+)?)', caseSensitive: false);

/// (lat, lng) of a booking address: its `geo` pin, else the customer app's
/// older "Map: 28.61234, 77.20901" landmark text. Mirrors the API's
/// lib/geoDistance.ts addressPoint().
(double, double)? addressPin(Map<String, dynamic>? address) {
  bool ok(double lat, double lng) =>
      lat.abs() <= 90 && lng.abs() <= 180 && !(lat == 0 && lng == 0);
  final geo = address?['geo'];
  if (geo is Map) {
    final lat = (geo['lat'] as num?)?.toDouble();
    final lng = (geo['lng'] as num?)?.toDouble();
    if (lat != null && lng != null && ok(lat, lng)) return (lat, lng);
  }
  final match = _mapPinText.firstMatch(address?['landmark'] as String? ?? '');
  if (match == null) return null;
  final lat = double.tryParse(match.group(1)!);
  final lng = double.tryParse(match.group(2)!);
  return lat != null && lng != null && ok(lat, lng) ? (lat, lng) : null;
}
