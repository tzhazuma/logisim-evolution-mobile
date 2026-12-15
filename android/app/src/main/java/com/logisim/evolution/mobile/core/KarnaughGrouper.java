package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/**
 * Prime-implicant grouping for a 1-4 variable Karnaugh map.
 *
 * <p>Cells holding {@code 1} form the on-set, {@code X} cells act as don't-cares and may be
 * merged into groups, while {@code 0} and {@code E} cells are never covered. Prime implicants
 * are produced with Quine-McCluskey; essential primes plus an exact minimum remaining cover
 * select the groups shown for the map, using the same term ordering and {@code ¬}/{@code ·}/
 * {@code +} formatting as {@link BooleanExpression}. Each selected group carries its product
 * term, its cube ({@code mask}/{@code value}) and the truth-table row indices of every cell it
 * covers so views can draw and toggle the group.
 *
 * <p>Degenerate columns are safe: no {@code 1} cells produce no groups and expression
 * {@code "0"}; a column whose cells are all {@code 1}/{@code X} produces a single full-map
 * group with term {@code "1"}.
 */
public final class KarnaughGrouper {

    public static final String CONST_ZERO = "0";
    public static final String CONST_ONE = "1";

    private KarnaughGrouper() {
    }

    /** One selected implicant group of the map. Immutable. */
    public static final class Group {
        private final int index;
        private final int mask;
        private final int value;
        private final String term;
        private final int[] cells;
        private final boolean usesDontCare;

        private Group(int index, int mask, int value, String term, int[] cells,
                boolean usesDontCare) {
            this.index = index;
            this.mask = mask;
            this.value = value;
            this.term = term;
            this.cells = cells;
            this.usesDontCare = usesDontCare;
        }

        /** Zero-based position in the selected cover / expression order. */
        public int index() {
            return index;
        }

        /** Constrained variable bits; a 1 bit means the input appears as a literal. */
        public int mask() {
            return mask;
        }

        /** Required values of the constrained bits, aligned with {@link #mask()}. */
        public int value() {
            return value;
        }

        /** Product term text, e.g. {@code ¬A·B}; {@code "1"} for the whole-map group. */
        public String term() {
            return term;
        }

        /** Truth-table row indices of all cells in this group, ascending. */
        public int[] cells() {
            return cells.clone();
        }

        public int cellCount() {
            return cells.length;
        }

        /** True when {@code truthTableIndex} is one of the cells covered by this group. */
        public boolean coversCell(int truthTableIndex) {
            return (truthTableIndex & mask) == value;
        }

        /** True when at least one covered cell is an {@code X} don't-care. */
        public boolean usesDontCare() {
            return usesDontCare;
        }
    }

    /** Complete grouping result for one output column. Immutable. */
    public static final class Result {
        private final List<Group> groups;
        private final String expression;
        private final boolean hasDontCares;
        private final int primeImplicantCount;

        private Result(List<Group> groups, String expression, boolean hasDontCares,
                int primeImplicantCount) {
            this.groups = List.copyOf(groups);
            this.expression = expression;
            this.hasDontCares = hasDontCares;
            this.primeImplicantCount = primeImplicantCount;
        }

        /** Selected prime-implicant groups in SOP term order. */
        public List<Group> groups() {
            return groups;
        }

        public int groupCount() {
            return groups.size();
        }

        /** SOP text built from the selected groups, or {@code "0"} when there are none. */
        public String expression() {
            return expression;
        }

        /** True when the column contains at least one {@code X} cell. */
        public boolean hasDontCares() {
            return hasDontCares;
        }

        /** Number of prime implicants that cover at least one {@code 1} cell. */
        public int primeImplicantCount() {
            return primeImplicantCount;
        }
    }

    private static final class Term {
        final int mask;
        final int value;

        Term(int mask, int value) {
            this.mask = mask;
            this.value = value & mask;
        }

        int key() {
            return (mask << KarnaughMap.MAX_VARIABLES) | value;
        }

        boolean covers(int minterm) {
            return (minterm & mask) == value;
        }

        int literalCount() {
            return Integer.bitCount(mask);
        }
    }

    /**
     * Computes prime-implicant groups for one output column.
     *
     * @param inputNames input names in truth-table column order (first input is MSB)
     * @param columnValues one symbol ({@code 0}, {@code 1}, {@code X}, {@code E}) per row
     */
    public static Result group(List<String> inputNames, List<String> columnValues) {
        if (inputNames == null) {
            throw new IllegalArgumentException("inputNames 不能为空");
        }
        final int n = inputNames.size();
        if (n < 1 || n > KarnaughMap.MAX_VARIABLES) {
            throw new IllegalArgumentException("Karnaugh 图仅支持 1–"
                    + KarnaughMap.MAX_VARIABLES + " 个变量，当前为 " + n + " 个");
        }
        for (final String name : inputNames) {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("输入变量名不能为空");
            }
        }
        final int total = 1 << n;
        if (columnValues == null || columnValues.size() != total) {
            throw new IllegalArgumentException("输出列长度应为 " + total + "，实际为 "
                    + (columnValues == null ? "null" : columnValues.size()));
        }

        final List<Integer> ones = new ArrayList<>();
        final List<Integer> allowed = new ArrayList<>();
        boolean hasDontCares = false;
        for (int i = 0; i < total; i++) {
            final String symbol = columnValues.get(i);
            if (!KarnaughMap.isCellSymbol(symbol)) {
                throw new IllegalArgumentException("K 图单元格只支持 0/1/X/E，实际为: " + symbol);
            }
            if ("1".equals(symbol)) {
                ones.add(i);
                allowed.add(i);
            } else if ("X".equals(symbol)) {
                hasDontCares = true;
                allowed.add(i);
            }
        }
        if (ones.isEmpty()) {
            return new Result(List.of(), CONST_ZERO, hasDontCares, 0);
        }
        if (allowed.size() == total) {
            final Group whole = buildGroup(0, 0, inputNames, columnValues, hasDontCares, total);
            return new Result(List.of(whole), whole.term(), hasDontCares, 1);
        }

        final List<Term> primes = primeImplicants(n, allowed);
        final List<Term> covering = new ArrayList<>(primes.size());
        for (final Term prime : primes) {
            for (final int one : ones) {
                if (prime.covers(one)) {
                    covering.add(prime);
                    break;
                }
            }
        }
        final List<Term> selected = selectCover(n, ones, covering);
        selected.sort(termOrder(n));

        final List<Group> groups = new ArrayList<>(selected.size());
        for (final Term term : selected) {
            final String label = formatTerm(inputNames, term);
            final int[] cells = new int[total];
            int count = 0;
            boolean dontCare = false;
            for (int i = 0; i < total; i++) {
                if (!term.covers(i)) {
                    continue;
                }
                cells[count++] = i;
                if ("X".equals(columnValues.get(i))) {
                    dontCare = true;
                }
            }
            final int[] trimmed = java.util.Arrays.copyOf(cells, count);
            groups.add(new Group(groups.size(), term.mask, term.value, label, trimmed, dontCare));
        }
        final String expression = groups.isEmpty() ? CONST_ZERO : formatSop(inputNames, selected);
        return new Result(groups, expression, hasDontCares, covering.size());
    }

    private static Group buildGroup(int mask, int value, List<String> inputNames,
            List<String> columnValues, boolean hasDontCares, int total) {
        final Term term = new Term(mask, value);
        final int[] cells = new int[total];
        int count = 0;
        boolean dontCare = false;
        for (int i = 0; i < total; i++) {
            if (!term.covers(i)) {
                continue;
            }
            cells[count++] = i;
            if ("X".equals(columnValues.get(i))) {
                dontCare = true;
            }
        }
        final String label = formatTerm(inputNames, term);
        return new Group(0, mask, value, label, java.util.Arrays.copyOf(cells, count), dontCare);
    }

    private static List<Term> primeImplicants(int n, List<Integer> allowed) {
        final int fullMask = (1 << n) - 1;
        final Set<Integer> initialKeys = new HashSet<>();
        final List<Term> current = new ArrayList<>(allowed.size());
        for (final int minterm : allowed) {
            final Term term = new Term(fullMask, minterm);
            if (initialKeys.add(term.key())) {
                current.add(term);
            }
        }
        final List<Term> primes = new ArrayList<>();
        while (!current.isEmpty()) {
            final List<Term> next = new ArrayList<>();
            final Set<Integer> nextKeys = new HashSet<>();
            final boolean[] used = new boolean[current.size()];
            for (int i = 0; i < current.size(); i++) {
                final Term a = current.get(i);
                for (int j = i + 1; j < current.size(); j++) {
                    final Term b = current.get(j);
                    if (a.mask != b.mask) {
                        continue;
                    }
                    final int diff = a.value ^ b.value;
                    if (diff != 0 && (diff & (diff - 1)) == 0) {
                        used[i] = true;
                        used[j] = true;
                        final Term combined = new Term(a.mask & ~diff, a.value & ~diff);
                        if (nextKeys.add(combined.key())) {
                            next.add(combined);
                        }
                    }
                }
            }
            for (int i = 0; i < current.size(); i++) {
                if (!used[i]) {
                    primes.add(current.get(i));
                }
            }
            current.clear();
            current.addAll(next);
        }
        return primes;
    }

    private static List<Term> selectCover(int n, List<Integer> ones, List<Term> primes) {
        final int primeCount = primes.size();
        final int mintermCount = ones.size();
        final int[] coverage = new int[primeCount];
        for (int p = 0; p < primeCount; p++) {
            final Term term = primes.get(p);
            int bits = 0;
            for (int i = 0; i < mintermCount; i++) {
                if (term.covers(ones.get(i))) {
                    bits |= 1 << i;
                }
            }
            coverage[p] = bits;
        }

        final boolean[] essential = new boolean[primeCount];
        int coveredByEssential = 0;
        for (int i = 0; i < mintermCount; i++) {
            int found = -1;
            int count = 0;
            for (int p = 0; p < primeCount; p++) {
                if ((coverage[p] & (1 << i)) != 0) {
                    found = p;
                    count++;
                }
            }
            if (count == 1) {
                essential[found] = true;
                coveredByEssential |= coverage[found];
            }
        }
        final List<Term> selected = new ArrayList<>();
        for (int p = 0; p < primeCount; p++) {
            if (essential[p]) {
                selected.add(primes.get(p));
            }
        }
        int remaining = ((1 << mintermCount) - 1) & ~coveredByEssential;
        if (remaining == 0) {
            return selected;
        }

        final List<Integer> candidateList = new ArrayList<>();
        for (int p = 0; p < primeCount; p++) {
            if (!essential[p] && (coverage[p] & remaining) != 0) {
                candidateList.add(p);
            }
        }
        final java.util.Comparator<Term> orderTerms = termOrder(n);
        candidateList.sort((a, b) -> {
            final int cmp = orderTerms.compare(primes.get(a), primes.get(b));
            return cmp != 0 ? cmp : Integer.compare(a, b);
        });
        final int candidateCount = candidateList.size();
        final Term[] candidateTerms = new Term[candidateCount];
        final int[] candidateCoverage = new int[candidateCount];
        final int[] candidateLiterals = new int[candidateCount];
        for (int i = 0; i < candidateCount; i++) {
            final int p = candidateList.get(i);
            candidateTerms[i] = primes.get(p);
            candidateCoverage[i] = coverage[p];
            candidateLiterals[i] = candidateTerms[i].literalCount();
        }
        final int[] minCandidates = new int[mintermCount];
        for (int i = 0; i < mintermCount; i++) {
            if ((remaining & (1 << i)) == 0) {
                continue;
            }
            int count = 0;
            for (int c = 0; c < candidateCount; c++) {
                if ((candidateCoverage[c] & (1 << i)) != 0) {
                    count++;
                }
            }
            minCandidates[i] = count;
        }
        final int[] order = new int[candidateCount];
        for (int i = 0; i < candidateCount; i++) {
            order[i] = i;
        }
        // Insertion sort: fewer literals first, then candidate order (term order).
        for (int i = 1; i < candidateCount; i++) {
            final int value = order[i];
            int j = i - 1;
            while (j >= 0 && candidateLiterals[order[j]] > candidateLiterals[value]) {
                order[j + 1] = order[j];
                j--;
            }
            order[j + 1] = value;
        }

        final Search search = new Search(candidateCoverage, candidateLiterals, minCandidates,
                remaining, mintermCount, candidateCount);
        search.run(order);
        int[] picks = search.bestPicks;
        if (search.aborted || picks == null) {
            picks = greedyCover(candidateCoverage, candidateLiterals, remaining, order,
                    mintermCount);
        }
        for (final int pick : picks) {
            selected.add(candidateTerms[pick]);
        }
        return selected;
    }

    private static int[] greedyCover(int[] coverage, int[] literals, int remaining,
            int[] order, int mintermCount) {
        final int[] picks = new int[order.length];
        int count = 0;
        int uncovered = remaining;
        while (uncovered != 0) {
            int best = -1;
            int bestGain = 0;
            int bestLiterals = Integer.MAX_VALUE;
            for (final int pick : order) {
                final int gain = Integer.bitCount(coverage[pick] & uncovered);
                if (gain == 0) {
                    continue;
                }
                if (gain > bestGain || (gain == bestGain && literals[pick] < bestLiterals)) {
                    best = pick;
                    bestGain = gain;
                    bestLiterals = literals[pick];
                }
            }
            if (best < 0) {
                break;
            }
            picks[count++] = best;
            uncovered &= ~coverage[best];
        }
        final int[] result = new int[count];
        System.arraycopy(picks, 0, result, 0, count);
        return result;
    }

    private static final class Search {
        private final int[] coverage;
        private final int[] literals;
        private final int[] minCandidates;
        private final int mintermCount;
        private final int startRemaining;
        private final int[] startPicks;

        int bestTerms = Integer.MAX_VALUE;
        int bestLiterals = Integer.MAX_VALUE;
        int[] bestPicks;
        boolean aborted;
        int nodes;

        Search(int[] coverage, int[] literals, int[] minCandidates, int remaining,
                int mintermCount, int candidateCount) {
            this.coverage = coverage;
            this.literals = literals;
            this.minCandidates = minCandidates;
            this.mintermCount = mintermCount;
            this.startRemaining = remaining;
            this.startPicks = new int[candidateCount];
        }

        void run(int[] order) {
            search(startRemaining, startPicks, 0, 0, order);
        }

        private void search(int uncovered, int[] picks, int depth, int literalCount,
                int[] order) {
            if (aborted) {
                return;
            }
            if (uncovered == 0) {
                if (depth < bestTerms || (depth == bestTerms && literalCount < bestLiterals)) {
                    bestTerms = depth;
                    bestLiterals = literalCount;
                    bestPicks = java.util.Arrays.copyOf(picks, depth);
                }
                return;
            }
            if (depth + 1 > bestTerms) {
                return;
            }
            if (depth + 1 == bestTerms) {
                int minLiteral = Integer.MAX_VALUE;
                for (final int c : order) {
                    if ((coverage[c] & uncovered) != 0) {
                        minLiteral = Math.min(minLiteral, literals[c]);
                    }
                }
                if (minLiteral == Integer.MAX_VALUE || literalCount + minLiteral > bestLiterals) {
                    return;
                }
            }
            if (++nodes > 200_000) {
                aborted = true;
                return;
            }
            int pivot = -1;
            int pivotCount = Integer.MAX_VALUE;
            for (int i = 0; i < mintermCount; i++) {
                if ((uncovered & (1 << i)) == 0) {
                    continue;
                }
                final int count = minCandidates[i];
                if (count < pivotCount) {
                    pivotCount = count;
                    pivot = i;
                    if (count <= 1) {
                        break;
                    }
                }
            }
            if (pivot < 0) {
                return;
            }
            for (final int pick : order) {
                if ((coverage[pick] & (1 << pivot)) == 0) {
                    continue;
                }
                picks[depth] = pick;
                search(uncovered & ~coverage[pick], picks, depth + 1,
                        literalCount + literals[pick], order);
                if (aborted) {
                    return;
                }
            }
        }
    }

    /**
     * Canonical SOP term order: compare literals in input-column order, preferring that a term
     * has a literal at the earliest differing input and, for the same input, a negated literal
     * before a positive one.
     */
    private static java.util.Comparator<Term> termOrder(int n) {
        return (a, b) -> {
            for (int i = 0; i < n; i++) {
                final int bit = 1 << (n - 1 - i);
                final boolean inA = (a.mask & bit) != 0;
                final boolean inB = (b.mask & bit) != 0;
                if (inA != inB) {
                    return inA ? -1 : 1;
                }
                if (inA) {
                    final boolean negA = (a.value & bit) == 0;
                    final boolean negB = (b.value & bit) == 0;
                    if (negA != negB) {
                        return negA ? -1 : 1;
                    }
                }
            }
            return 0;
        };
    }

    private static String formatSop(List<String> inputNames, List<Term> terms) {
        final StringBuilder builder = new StringBuilder();
        for (int index = 0; index < terms.size(); index++) {
            if (index > 0) {
                builder.append(" + ");
            }
            builder.append(formatTerm(inputNames, terms.get(index)));
        }
        return builder.toString();
    }

    private static String formatTerm(List<String> inputNames, Term term) {
        if (term.mask == 0) {
            return CONST_ONE;
        }
        final int n = inputNames.size();
        final StringBuilder builder = new StringBuilder();
        boolean first = true;
        for (int i = 0; i < n; i++) {
            final int bit = 1 << (n - 1 - i);
            if ((term.mask & bit) == 0) {
                continue;
            }
            if (!first) {
                builder.append('·');
            }
            if ((term.value & bit) == 0) {
                builder.append('¬');
            }
            builder.append(inputNames.get(i));
            first = false;
        }
        return first ? CONST_ONE : builder.toString();
    }
}
