import {
  DEFAULT_DORM_FILTERS,
  type Dorm,
  type DormAvailability,
  type DormFilters,
  type DormPreferences,
  type UserCoordinates,
} from '@/types/dorm';

const EARTH_RADIUS_KM = 6371;

function toRadians(value: number) {
  return (value * Math.PI) / 180;
}

export function getDistanceKm(from: UserCoordinates, to: UserCoordinates) {
  const latitudeDelta = toRadians(to.latitude - from.latitude);
  const longitudeDelta = toRadians(to.longitude - from.longitude);
  const startLatitude = toRadians(from.latitude);
  const endLatitude = toRadians(to.latitude);
  const a =
    Math.sin(latitudeDelta / 2) ** 2 +
    Math.cos(startLatitude) * Math.cos(endLatitude) * Math.sin(longitudeDelta / 2) ** 2;

  return EARTH_RADIUS_KM * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function getAvailability(row: Record<string, any>): DormAvailability {
  const maxTenants = Math.max(1, Number(row.max_tenants) || 1);
  const activeRentals = Array.isArray(row.rentals)
    ? row.rentals.filter((r: any) => r && (r.status === 'active' || !r.status)).length
    : 0;
  const occupied = Math.max(0, Number(row.occupied_tenants) || activeRentals);
  const slots = maxTenants - occupied;

  if (row.available === false || slots <= 0) {
    return row.availability_status === 'reserved' ? 'reserved' : 'unavailable';
  }
  if (
    row.availability_status === 'available' ||
    row.availability_status === 'reserved' ||
    row.availability_status === 'unavailable'
  ) {
    return row.availability_status;
  }
  return 'available';
}

export function normalizeDorm(row: Record<string, any>): Dorm {
  const reviews = Array.isArray(row.dorm_reviews) ? row.dorm_reviews : [];
  const ratings = reviews
    .map((review: { rating?: unknown }) => Number(review?.rating))
    .filter((rating: number) => Number.isFinite(rating) && rating >= 1 && rating <= 5);
  const ratingCount = Number(row.rating_count) || ratings.length;
  const ratingAverage =
    Number(row.rating_average) ||
    (ratings.length > 0
      ? ratings.reduce((total: number, rating: number) => total + rating, 0) / ratings.length
      : 0);

  const maxTenants = Math.max(1, Number(row.max_tenants) || 1);
  const activeRentals = Array.isArray(row.rentals)
    ? row.rentals.filter((r: any) => r && (r.status === 'active' || !r.status)).length
    : 0;
  const occupiedTenants = Math.max(0, Number(row.occupied_tenants) || activeRentals);
  const availableSlots = Math.max(0, maxTenants - occupiedTenants);
  const isAvailable = row.available !== false && availableSlots > 0;

  return {
    ...row,
    dorm_id: String(row.dorm_id),
    owner_id: String(row.owner_id ?? ''),
    name: String(row.name ?? 'Unnamed property'),
    address: String(row.address ?? 'Address unavailable'),
    price: Number(row.price) || 0,
    latitude: Number(row.latitude),
    longitude: Number(row.longitude),
    images: Array.isArray(row.images) ? row.images.filter((item: unknown) => typeof item === 'string') : [],
    amenities: Array.isArray(row.amenities) ? row.amenities : [],
    utilities: Array.isArray(row.utilities) ? row.utilities : [],
    house_rules: Array.isArray(row.house_rules) ? row.house_rules : [],
    max_tenants: maxTenants,
    occupied_tenants: occupiedTenants,
    available_slots: availableSlots,
    available: isAvailable,
    availability_status: getAvailability(row),
    rating_average: Math.round(ratingAverage * 10) / 10,
    rating_count: ratingCount,
    distance_km: null,
    ranking_score: 0,
    preference_match_score: null,
  };
}

function includesEvery(source: string[], selected: string[]) {
  const clean = (value: string) => value.toLowerCase().replace(/[^a-z0-9]/g, '');
  const normalized = source.map(clean);
  return selected.every((item) => normalized.some((value) => value.includes(clean(item))));
}

function hasCurfew(value?: string | null) {
  return Boolean(value?.trim() && !/^(no curfew|none|24 hours|24\/7)$/i.test(value.trim()));
}

function hasParking(value?: string | null) {
  return Boolean(value?.trim() && !/^(none|no|not available|no parking)$/i.test(value.trim()));
}

function searchWords(value: string) {
  return value.normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
    .replace(/\bwi[\s-]*fi\b/g, 'wifi').match(/[a-z0-9]+/g) || [];
}

/** Prefixes match whole word starts: "Le" finds "Lebron", not the middle of "Electricity". */
export function matchesDormQuery(dorm: Dorm, query: string) {
  if (!query.trim()) return true;
  const requested = searchWords(query);
  if (requested.length === 0) return false;
  const words = searchWords([dorm.name, dorm.address, ...dorm.amenities, ...dorm.utilities].join(' '));
  return requested.every((term) => words.some((word) => word.startsWith(term)));
}

export function matchesDormFilters(dorm: Dorm, filters: DormFilters, location: UserCoordinates | null) {
  if (!matchesDormQuery(dorm, filters.query)) return false;
  if (filters.minPrice !== null && dorm.price < filters.minPrice) return false;
  if (filters.maxPrice !== null && dorm.price > filters.maxPrice) return false;
  if (filters.genderPolicy && dorm.gender_policy?.toLowerCase() !== filters.genderPolicy.toLowerCase()) return false;
  if (filters.lguCertified && !dorm.lgu_certified) return false;
  if (filters.petFriendly && !dorm.pet_friendly) return false;
  if (filters.parkingRequired && !hasParking(dorm.parking_info)) return false;
  if (filters.roomTypes.length > 0 && !filters.roomTypes.some((value) => dorm.room_type?.toLowerCase() === value.toLowerCase())) return false;
  if (filters.curfewPolicy === 'with-curfew' && !hasCurfew(dorm.curfew)) return false;
  if (filters.curfewPolicy === 'no-curfew' && hasCurfew(dorm.curfew)) return false;
  if (filters.onlyAvailable && dorm.availability_status !== 'available') return false;
  if (!includesEvery(dorm.amenities, filters.amenities)) return false;
  if (!includesEvery(dorm.utilities, filters.utilities)) return false;
  if (
    filters.parking.length > 0 &&
    !filters.parking.some((value) => dorm.parking_info?.toLowerCase().includes(value.toLowerCase()))
  ) return false;

  if (filters.radiusEnabled !== false && location) {
    if (!Number.isFinite(dorm.latitude) || !Number.isFinite(dorm.longitude)) return false;
    if (!Number.isFinite(filters.radiusKm) || filters.radiusKm <= 0) return false;
    if (getDistanceKm(location, dorm) > filters.radiusKm) return false;
  }
  return true;
}

export function hasDormPreferences(preferences: DormPreferences | null | undefined) {
  if (!preferences) return false;
  return Boolean(
    preferences.budget_min ||
    preferences.budget_max ||
    preferences.preferred_location?.trim() ||
    preferences.parking?.trim() ||
    preferences.pet_friendly || preferences.amenities?.length || preferences.utilities?.length || preferences.house_rules?.length || preferences.gender_policy || preferences.curfew || preferences.room_type || preferences.lgu_certified || preferences.furnished,
  );
}

export function getPreferenceScore(dorm: Dorm, preferences: DormPreferences | null) {
  if (!hasDormPreferences(preferences) || !preferences) return 0.5;

  const checks: boolean[] = [];
  preferences.amenities?.forEach((item) => checks.push(includesEvery(dorm.amenities, [item])));
  preferences.utilities?.forEach((item) => checks.push(includesEvery(dorm.utilities, [item])));
  preferences.house_rules?.forEach((item) => checks.push(includesEvery(dorm.house_rules || [], [item])));
  if (preferences.gender_policy) checks.push(dorm.gender_policy?.toLowerCase() === preferences.gender_policy.toLowerCase());
  if (preferences.room_type) checks.push(dorm.room_type?.toLowerCase() === preferences.room_type.toLowerCase());
  if (preferences.curfew) checks.push(preferences.curfew === 'No curfew' ? !hasCurfew(dorm.curfew) : preferences.curfew === 'With curfew' ? hasCurfew(dorm.curfew) : dorm.curfew === preferences.curfew);
  if (preferences.lgu_certified) checks.push(Boolean(dorm.lgu_certified));
  if (preferences.furnished) checks.push(Boolean(dorm.furnished));
  const minBudget = Number(preferences.budget_min) || 0;
  const maxBudget = Number(preferences.budget_max) || 0;
  if (minBudget || maxBudget) {
    checks.push((!minBudget || dorm.price >= minBudget) && (!maxBudget || dorm.price <= maxBudget));
  }
  if (preferences.pet_friendly) checks.push(Boolean(dorm.pet_friendly));
  if (preferences.parking?.trim()) {
    checks.push(Boolean(dorm.parking_info?.toLowerCase().includes(preferences.parking.toLowerCase())));
  }
  if (
    preferences.preferred_location?.trim() &&
    typeof preferences.latitude === 'number' && Number.isFinite(preferences.latitude) &&
    typeof preferences.longitude === 'number' && Number.isFinite(preferences.longitude)
  ) {
    const distance = getDistanceKm(
      { latitude: Number(preferences.latitude), longitude: Number(preferences.longitude) },
      dorm,
    );
    checks.push(distance <= Math.max(0.1, Number(preferences.radius_km) || 5));
  } else if (preferences.preferred_location?.trim()) {
    checks.push(matchesDormQuery(dorm, preferences.preferred_location));
  }
  return checks.length ? checks.filter(Boolean).length / checks.length : 0.5;
}

/** Soft ranking is used only for the explicitly labelled alternatives, never Matches. */
export function recommendDorms(
  dorms: Dorm[], filters: DormFilters, location: UserCoordinates | null,
  preferences: DormPreferences | null, matchedIds: ReadonlySet<string> = new Set(),
) {
  const score = (dorm: Dorm) => {
    const checks: number[] = [];
    const featureChecks = [
      [filters.lguCertified, Boolean(dorm.lgu_certified)],
      [filters.petFriendly, Boolean(dorm.pet_friendly)],
      [filters.parkingRequired, hasParking(dorm.parking_info)],
      [filters.onlyAvailable, dorm.availability_status === 'available'],
    ];
    featureChecks.forEach(([requested, matches]) => { if (requested) checks.push(matches ? 1 : 0); });
    if (filters.query.trim()) {
      const words = searchWords(filters.query);
      checks.push(words.length ? words.filter((word) => matchesDormQuery(dorm, word)).length / words.length : 0);
    }
    if (filters.minPrice !== null || filters.maxPrice !== null) {
      const lower = filters.minPrice ?? 0;
      const upper = filters.maxPrice ?? Infinity;
      const gap = dorm.price < lower ? lower - dorm.price : dorm.price > upper ? dorm.price - upper : 0;
      checks.push(1 / (1 + gap / Math.max(Number.isFinite(upper) ? upper : lower, 1)));
    }
    if (filters.genderPolicy) checks.push(dorm.gender_policy?.toLowerCase() === filters.genderPolicy.toLowerCase() ? 1 : 0);
    if (filters.roomTypes.length) checks.push(filters.roomTypes.some((type) => type.toLowerCase() === dorm.room_type?.toLowerCase()) ? 1 : 0);
    if (filters.curfewPolicy) checks.push((filters.curfewPolicy === 'with-curfew') === hasCurfew(dorm.curfew) ? 1 : 0);
    filters.amenities.forEach((item) => checks.push(includesEvery(dorm.amenities, [item]) ? 1 : 0));
    filters.utilities.forEach((item) => checks.push(includesEvery(dorm.utilities, [item]) ? 1 : 0));
    if (filters.parking.length) checks.push(filters.parking.some((item) => dorm.parking_info?.toLowerCase().includes(item.toLowerCase())) ? 1 : 0);
    if (filters.radiusEnabled && location && Number.isFinite(dorm.latitude) && Number.isFinite(dorm.longitude)) {
      checks.push(1 / (1 + getDistanceKm(location, dorm) / Math.max(filters.radiusKm, 0.1)));
    }
    const filterScore = checks.length ? checks.reduce((total, value) => total + value, 0) / checks.length : null;
    const preferenceScore = hasDormPreferences(preferences) ? getPreferenceScore(dorm, preferences) : null;
    // Bayesian rating keeps one five-star review from outranking an established property automatically.
    const ratingScore = ((dorm.rating_average * dorm.rating_count + 3 * 5) / (dorm.rating_count + 5)) / 5;
    if (filterScore === null && preferenceScore === null) return ratingScore;
    return (filterScore ?? preferenceScore ?? 0) * 0.5 + (preferenceScore ?? filterScore ?? 0) * 0.35 + ratingScore * 0.15;
  };
  return rankDorms(dorms.filter((dorm) => !matchedIds.has(dorm.dorm_id)), filters, location, preferences)
    .map((dorm) => ({ dorm, score: score(dorm) }))
    .sort((a, b) => b.score - a.score || b.dorm.rating_count - a.dorm.rating_count || a.dorm.dorm_id.localeCompare(b.dorm.dorm_id))
    .map(({ dorm }) => dorm);
}

export function rankDorms(
  dorms: Dorm[],
  filters: DormFilters = DEFAULT_DORM_FILTERS,
  location: UserCoordinates | null = null,
  preferences: DormPreferences | null = null,
) {
  return dorms
    .map((dorm) => {
      const hasCoordinates = Number.isFinite(dorm.latitude) && Number.isFinite(dorm.longitude);
      const distanceKm = location && hasCoordinates ? getDistanceKm(location, dorm) : null;
      const ratingQuality = (dorm.rating_average / 5) * 45;
      const ratingConfidence = Math.min(Math.log1p(dorm.rating_count) / Math.log1p(20), 1) * 15;
      const distanceScore = distanceKm === null
        ? 12.5
        : Math.max(0, 1 - distanceKm / Math.max(filters.radiusKm, 1)) * 25;
      const basePreferenceScore = getPreferenceScore(dorm, preferences);
      const similarity = Number(dorm.tenant_preference_similarity);
      const tenantPreferenceBoost = hasDormPreferences(preferences) && Number.isFinite(similarity)
        ? Math.round(Math.max(0, Math.min(1, similarity)) * 5)
        : 0;
      const personalMatchScore = hasDormPreferences(preferences)
        ? Math.min(100, Math.round(basePreferenceScore * 100) + tenantPreferenceBoost)
        : null;
      const score =
        ratingQuality +
        ratingConfidence +
        distanceScore +
        (personalMatchScore === null ? basePreferenceScore : personalMatchScore / 100) * 10 +
        (dorm.available_slots > 0 ? 5 : 0) +
        (dorm.is_featured ? 2 : 0);

      return {
        ...dorm,
        distance_km: distanceKm === null ? null : Math.round(distanceKm * 10) / 10,
        ranking_score: Math.round(Math.min(100, score)),
        // Personal fit plus a capped, anonymized similarity boost from opted-in active tenants.
        preference_match_score: personalMatchScore,
        tenant_preference_boost: personalMatchScore === null ? null : personalMatchScore - Math.round(basePreferenceScore * 100),
      };
    })
    .sort((left, right) =>
      right.ranking_score - left.ranking_score ||
      right.rating_average - left.rating_average ||
      left.price - right.price,
    );
}

export function filterAndRankDorms(
  dorms: Dorm[],
  filters: DormFilters,
  location: UserCoordinates | null,
  preferences: DormPreferences | null = null,
) {
  return rankDorms(
    dorms.filter((dorm) => matchesDormFilters(dorm, filters, location)),
    filters,
    location,
    preferences,
  );
}

export function formatPeso(value: number) {
  return `₱${Math.round(value).toLocaleString('en-PH')}`;
}

export function getPriceBand(price: number, average: number) {
  if (average > 0 && price <= average * 0.85) return 'cheaper' as const;
  if (average > 0 && price >= average * 1.15) return 'expensive' as const;
  return 'average' as const;
}

export interface DemandPredictionResult {
  level: 'high' | 'moderate' | 'low';
  label: string;
  badge: string;
  occupancyRate: number;
  availableSlots: number;
  color: string;
}

export function getDemandPrediction(dorm: Dorm): DemandPredictionResult {
  const maxTenants = Math.max(1, dorm.max_tenants || 1);
  const occupied = Math.min(maxTenants, Math.max(0, dorm.occupied_tenants || 0));
  const availableSlots = Math.max(0, dorm.available_slots ?? (maxTenants - occupied));
  const occupancyRate = Math.round((occupied / maxTenants) * 100);

  // High demand: >=75% occupied OR 2 or fewer slots left OR high ranking score
  if (!dorm.available || availableSlots === 0 || occupancyRate >= 75 || availableSlots <= 2) {
    return {
      level: 'high',
      label: 'Likely to become fully occupied soon',
      badge: '🔥 High Demand',
      occupancyRate,
      availableSlots,
      color: '#EF4444',
    };
  }

  // Moderate demand: >=40% occupied OR rating >= 4.0
  if (occupancyRate >= 40 || (dorm.rating_average || 0) >= 4.0) {
    return {
      level: 'moderate',
      label: 'Moderate occupancy velocity',
      badge: '⚡ Moderate Demand',
      occupancyRate,
      availableSlots,
      color: '#FBBF24',
    };
  }

  return {
    level: 'low',
    label: 'Normal availability',
    badge: '🟢 Steady Availability',
    occupancyRate,
    availableSlots,
    color: '#34D399',
  };
}
