import { useState } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { PRICING } from '../../lib/constants';

type Period = 'monthly' | 'yearly';

const YEARLY_SAVINGS_AMOUNT = ((PRICING.monthly.price * 12) - PRICING.yearly.price).toFixed(2);

const FEATURES = [
  'Grid Mode, Hint Mode, Action Mode',
  'Scroll Mode for any scroll area',
  'Vim-style cursor navigation',
  'Drag & drop from keyboard',
  'Fully customizable keybindings',
  'Native macOS performance',
  'Regular updates & new features',
];

export default function PricingToggle() {
  const [period, setPeriod] = useState<Period>('yearly');
  const isYearly = period === 'yearly';

  return (
    <div className="pricing-root">
      {/* Toggle */}
      <div className="billing-toggle" role="group" aria-label="Billing period">
        <button
          className={`billing-btn ${!isYearly ? 'selected' : ''}`}
          onClick={() => setPeriod('monthly')}
          aria-pressed={!isYearly}
        >
          Monthly
        </button>
        <div className="toggle-sep" aria-hidden="true" />
        <button
          className={`billing-btn ${isYearly ? 'selected' : ''}`}
          onClick={() => setPeriod('yearly')}
          aria-pressed={isYearly}
        >
          Yearly
          <span className="save-pill">Save {PRICING.yearly.savings}%</span>
        </button>
      </div>

      {/* Card */}
      <div className="pricing-card">
        {/* Price column */}
        <div className="price-col">
          <div className="price-display">
            <span className="price-currency">€</span>
            <AnimatePresence mode="wait" initial={false}>
              <motion.span
                key={period}
                className="price-amount"
                initial={{ opacity: 0, y: -10 }}
                animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0, y: 10 }}
                transition={{ duration: 0.16, ease: [0.16, 1, 0.3, 1] }}
              >
                {isYearly ? PRICING.yearly.price : PRICING.monthly.price}
              </motion.span>
            </AnimatePresence>
            <span className="price-period">/{isYearly ? 'year' : 'month'}</span>
          </div>

          <p className={`price-sub ${!isYearly ? 'hidden' : ''}`}>
            Just €{PRICING.yearly.monthlyEquivalent}/month · save €{YEARLY_SAVINGS_AMOUNT}/year
          </p>

          <a href="#download" className="cta-btn">
            Start 14-Day Free Trial
          </a>

          <p className="trust-line">No credit card required · Cancel anytime</p>
        </div>

        {/* Vertical divider */}
        <div className="card-divider" aria-hidden="true" />

        {/* Features column */}
        <div className="features-col">
          <p className="features-label">Everything included</p>
          <ul className="feature-list">
            {FEATURES.map((f) => (
              <li key={f} className="feature-item">
                <svg width="15" height="15" viewBox="0 0 15 15" fill="none" aria-hidden="true">
                  <path d="M2.5 7.5l3.5 3.5 6.5-7" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>
                </svg>
                {f}
              </li>
            ))}
          </ul>
        </div>
      </div>

      <style>{`
        .pricing-root {
          display: flex;
          flex-direction: column;
          align-items: center;
          gap: 1.5rem;
          width: 100%;
          max-width: 820px;
          margin: 0 auto;
        }

        /* ── Toggle ── */
        .billing-toggle {
          display: inline-flex;
          align-items: center;
          padding: 4px;
          background: rgba(255,255,255,0.04);
          border: 1px solid rgba(255,255,255,0.08);
          border-radius: 10px;
        }

        .billing-btn {
          display: inline-flex;
          align-items: center;
          gap: 0.45rem;
          padding: 0.5rem 1.125rem;
          background: none;
          border: none;
          border-radius: 7px;
          color: rgba(255,255,255,0.4);
          font-size: 0.9375rem;
          font-weight: 500;
          cursor: pointer;
          transition: color 0.15s, background 0.15s;
          font-family: inherit;
        }

        .billing-btn.selected {
          background: rgba(255,255,255,0.09);
          color: rgba(255,255,255,0.95);
        }

        .billing-btn:hover:not(.selected) {
          color: rgba(255,255,255,0.65);
        }

        .save-pill {
          padding: 0.1rem 0.4rem;
          border-radius: 4px;
          font-size: 0.6875rem;
          font-weight: 600;
          background: rgba(0,255,255,0.12);
          color: hsl(180,100%,62%);
        }

        .toggle-sep {
          width: 1px;
          height: 1.125rem;
          background: rgba(255,255,255,0.08);
          margin: 0 2px;
        }

        /* ── Card ── */
        .pricing-card {
          width: 100%;
          display: grid;
          grid-template-columns: 1fr 1px 1fr;
          gap: 0;
          padding: 2.75rem 3rem;
          border-radius: 20px;
          background:
            linear-gradient(
              160deg,
              rgba(255,255,255,0.07) 0%,
              rgba(255,255,255,0.025) 100%
            ) padding-box,
            linear-gradient(
              135deg,
              rgba(0,255,255,0.5) 0%,
              rgba(255,255,255,0.07) 45%,
              rgba(255,127,0,0.4) 100%
            ) border-box;
          border: 1px solid transparent;
          box-shadow:
            0 0 100px rgba(0,255,255,0.04),
            0 1px 0 rgba(255,255,255,0.06) inset,
            0 32px 56px rgba(0,0,0,0.4);
        }

        /* ── Price column ── */
        .price-col {
          display: flex;
          flex-direction: column;
          padding-right: 3rem;
        }

        .price-display {
          display: flex;
          align-items: baseline;
          gap: 3px;
          line-height: 1;
          margin-bottom: 0.5rem;
        }

        .price-currency {
          font-size: 1.625rem;
          font-weight: 600;
          color: rgba(255,255,255,0.4);
          align-self: flex-start;
          padding-top: 0.875rem;
        }

        .price-amount {
          font-size: 5.5rem;
          font-weight: 700;
          letter-spacing: -0.04em;
          line-height: 1;
          display: inline-block;
        }

        .price-period {
          font-size: 1.0625rem;
          color: rgba(255,255,255,0.35);
          align-self: flex-end;
          padding-bottom: 0.375rem;
        }

        .price-sub {
          font-size: 0.875rem;
          color: rgba(255,255,255,0.38);
          margin: 0 0 1.75rem;
          transition: opacity 0.2s;
        }

        .price-sub.hidden {
          opacity: 0;
          pointer-events: none;
        }

        .cta-btn {
          display: block;
          padding: 0.9375rem 1.25rem;
          background: hsl(30,100%,50%);
          color: white;
          font-weight: 600;
          font-size: 0.9375rem;
          text-decoration: none;
          border-radius: 10px;
          text-align: center;
          transition: filter 0.15s, transform 0.1s;
          letter-spacing: -0.01em;
          margin-bottom: 0.875rem;
        }

        .cta-btn:hover {
          filter: brightness(1.1);
          transform: translateY(-1px);
        }

        .cta-btn:active {
          transform: translateY(0);
        }

        .trust-line {
          font-size: 0.8125rem;
          color: rgba(255,255,255,0.28);
          margin: 0;
          text-align: center;
        }

        /* ── Divider ── */
        .card-divider {
          background: rgba(255,255,255,0.07);
          align-self: stretch;
        }

        /* ── Features column ── */
        .features-col {
          padding-left: 3rem;
          display: flex;
          flex-direction: column;
          justify-content: center;
        }

        .features-label {
          font-size: 0.6875rem;
          font-weight: 600;
          text-transform: uppercase;
          letter-spacing: 0.1em;
          color: rgba(255,255,255,0.28);
          margin: 0 0 1.125rem;
        }

        .feature-list {
          list-style: none;
          padding: 0;
          margin: 0;
          display: flex;
          flex-direction: column;
          gap: 0.8125rem;
        }

        .feature-item {
          display: flex;
          align-items: center;
          gap: 0.625rem;
          font-size: 0.9375rem;
          color: rgba(255,255,255,0.72);
          line-height: 1.4;
        }

        .feature-item svg {
          color: hsl(180,100%,58%);
          flex-shrink: 0;
        }

        /* ── Mobile ── */
        @media (max-width: 640px) {
          .pricing-card {
            grid-template-columns: 1fr;
            grid-template-rows: auto auto auto;
            padding: 2rem 1.75rem;
          }

          .price-col {
            padding-right: 0;
          }

          .card-divider {
            width: auto;
            height: 1px;
            margin: 1.75rem 0;
          }

          .features-col {
            padding-left: 0;
          }

          .price-amount {
            font-size: 4.5rem;
          }
        }
      `}</style>
    </div>
  );
}
